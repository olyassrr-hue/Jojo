import json, re, shutil, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
import prepare_models as p

def mul(a, b): return [[sum(a[i][k]*b[k][j] for k in range(4)) for j in range(4)] for i in range(4)]
def local(n):
    if "matrix" in n: return [[n["matrix"][c*4+r] for c in range(4)] for r in range(4)]
    x,y,z,w = n.get("rotation",[0,0,0,1]); s = n.get("scale",[1,1,1]); t = n.get("translation",[0,0,0])
    R = [[1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w)],[2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w)],[2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]]
    return [[R[i][j]*s[j] for j in range(3)]+[t[i]] for i in range(3)]+[[0,0,0,1]]

out = p.ROOT/"GameModels"; shutil.rmtree(out, ignore_errors=True); out.mkdir()
roster = []
for r in json.loads((p.OUT/"report.json").read_text()):
    if r["errors"]: continue
    # Active roster only: keep Diego Brando and Giorno Giovanna completely out.
    if any(x in r["file"].lower() for x in ("diego", "giorno")): continue
    f = p.ROOT/r["ready"]; d = p.load(f, [])[0]; nodes = d["nodes"]; world = {}
    def walk(i, m):
        world[i] = mul(m, local(nodes[i]))
        for c in nodes[i].get("children", []): walk(c, world[i])
    for i in d["scenes"][d.get("scene",0)]["nodes"]: walk(i, [[int(a==b) for b in range(4)] for a in range(4)])
    pts = [[world[j][k][3] for k in range(3)] for s in d.get("skins",[]) for j in s["joints"] if j in world]
    if not pts:
        for i,m in world.items():
            if "mesh" not in nodes[i]: continue
            for prim in d["meshes"][nodes[i]["mesh"]]["primitives"]:
                a = d["accessors"][prim["attributes"]["POSITION"]]
                for c in range(8):
                    v = [a["max" if c>>k&1 else "min"][k] for k in range(3)]+[1]
                    pts.append([sum(m[k][j]*v[j] for j in range(4)) for k in range(3)])
    lo = [min(x[k] for x in pts) for k in range(3)]; hi = [max(x[k] for x in pts) for k in range(3)]
    slug = Path(r["ready"]).parts[1]
    shutil.copytree(p.OUT/slug, out/slug)
    name = slug.replace("download_","").split("__")[0].replace("_"," ").title()
    nm = [n.get("name","").lower() for n in nodes]
    used, real = set(), []   # same renaming GLTFKit2 applies on device
    for n in nodes:
        base = n.get("name","").replace(".","_"); x, k = base, 1
        while x in used: x, k = f"{base}_{k}", k+1
        used.add(x); real.append(x)
    par = {c:i for i,n in enumerate(nodes) for c in n.get("children",[])}
    def under(i): return [c for x in nodes[i].get("children",[]) for c in [x]+under(x)]
    def dist(a,b): return sum((world[a][k][3]-world[b][k][3])**2 for k in range(3))**.5
    def hit(pool, rx): return next((j for j in pool if re.match(rx, nm[j]) and "adj" not in nm[j]), None)
    chains, torsos = [], []
    for sk in d.get("skins",[]):
        J = sk["joints"]
        for q,w in (("l","left"),("r","right")):
            for leg, top, end in ((False, rf"arm +shoulder {q}\.001|upper_arm\.{q}|{q}arm_|a\.{q}_|arm\.{q}_|{w} arm|mixamorig:{w}arm_", rf".*(wrist|hand)|arm\.{q}\.002_|h\.{q}_"),
                                  (True, rf"leg\.{q}_|thigh\.{q}_|{q}leg_|{w} leg|mixamorig:{w}upleg_", rf".*(foot|ankle)|leg\.{q}\.002_")):
                u = hit(J, top)
                if u is None: continue
                e = hit(under(u), end)
                if e is None:
                    deep = [c for c in under(u) if c in J]
                    if not deep: continue
                    e = max(deep, key=lambda c: dist(u,c))
                path = [e]
                while path[0] != u: path.insert(0, par[path[0]])
                if len(path) < 3: continue
                mid = min([c for c in path[1:-1] if "adj" not in nm[c]] or path[1:-1], key=lambda c: abs(dist(u,c)-dist(c,e)))
                chains.append({"leg":leg, "bones":[real[u], real[mid], real[e]]})
        torso = [hit(J, rx) for rx in (r"spine lower|spine_|mixamorig:spine_", r"spine upper|spine\.003|spine2|mixamorig:spine2",
                 r"head neck lower|neck|spine\.004", r"head neck upper|head_|mixamorig:head_|spine\.005")]
        torsos.append([real[t] if t is not None else "" for t in torso])
    print(name, "| limbs:", [c["bones"] for c in chains], "| torso:", torsos)
    roster.append({"chains":chains, "torsos":torsos, "name":name, "path":f"{slug}/{f.relative_to(p.OUT/slug)}", "minY":lo[1], "height":hi[1]-lo[1],
                   "cx":(lo[0]+hi[0])/2, "cz":(lo[2]+hi[2])/2, "yaw":0})
(out/"roster.json").write_text(json.dumps(roster, indent=1))
for x in roster: print("ROSTER", x["name"], round(x["height"],2), "limbs:", len(x["chains"]), "torso groups:", len(x["torsos"]) if x["chains"] else 0)
assert roster, "no usable models"
assert not any("diego" in x["path"].lower() or "giorno" in x["path"].lower() for x in roster), "excluded fighter leaked into roster"
