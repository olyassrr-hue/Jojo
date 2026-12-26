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
    def under(i): return [c for x in nodes[i].get("children",[]) for c in [x]+under(x)]
    def dist(a,b): return sum((world[a][k][3]-world[b][k][3])**2 for k in range(3))
    def hit(pool, rx): return next((j for j in pool if re.match(rx, nm[j])), None)
    chains, spines = [], []
    for sk in d.get("skins",[]):
        J = sk["joints"]
        for side,w in (("l","left"),("r","right")):
            for upper, lower in ((rf"arm +shoulder {side}\.001|upper_arm\.{side}|{side}arm_|a\.{side}_|arm\.{side}_|{w} arm_|mixamorig:{w}arm_", rf"arm +elbow {side}_|forearm\.{side}|{side}forearm_|a\.{side}\.001_|arm\.{side}\.001_|{w} elbow_|mixamorig:{w}forearm_"),
                                 (rf"leg\.{side}_|thigh\.{side}_|{side}leg_|{w} leg_|mixamorig:{w}upleg_", None)):
                u = hit(J, upper)
                if u is None: continue
                m = hit(under(u), lower) if lower else None
                base = m if m is not None else u
                kids = [c for c in nodes[base].get("children",[]) if c in J]
                if not kids: continue
                end = max(kids, key=lambda c: dist(base,c))
                c = [nodes[u]["name"]] + ([nodes[m]["name"]] if m is not None else []) + [nodes[end]["name"]]
                chains.append({"leg": lower is None, "bones": c})
        sp = hit(J, r"spine middle|spine\.002|spine1_|spine_|mixamorig:spine1_")
        if sp is not None: spines.append(nodes[sp]["name"])
    print(name, "arm chains", sum(not c["leg"] and len(c["bones"])==3 for c in chains), "legs", sum(c["leg"] for c in chains))
    roster.append({"chains":chains, "spines":spines, "name":name, "path":f"{slug}/{f.relative_to(p.OUT/slug)}", "minY":lo[1], "height":hi[1]-lo[1],
                   "cx":(lo[0]+hi[0])/2, "cz":(lo[2]+hi[2])/2, "yaw":0})
(out/"roster.json").write_text(json.dumps(roster, indent=1))
for x in roster: print(x["name"], round(x["height"],2))
assert roster, "no usable models"
