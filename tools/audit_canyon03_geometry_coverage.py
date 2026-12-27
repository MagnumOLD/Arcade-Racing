#!/usr/bin/env python3
"""Exhaustive Canyon03 COLLADA geometry/placement audit.

Reports every geometry instance in every source group with world-space bounds,
triangle counts, material symbols and terrain-like classification. Source is
Z-up; coordinates are reported in the original source basis.
"""
from __future__ import annotations
import argparse, csv, json, math, re, xml.etree.ElementTree as ET
from pathlib import Path
import numpy as np

NS = {"c": "http://www.collada.org/2005/11/COLLADASchema"}
GROUPS = ["TN", "XTu", "Roads", "RoadMarkings", "XOs", "XOu", "XSs", "XSu", "XWs", "XWu"]
GROUND_WORDS = re.compile(r"terrain|ground|earth|soil|cliff|rock|slope|bank|embank|gravel|grass|dirt|sand|mud|stone", re.I)
GROUND_MATERIALS = re.compile(r"TRT_.*CLIFF|ORG_EARTH|TRN_.*(GRASS|GRAVEL|SOIL|SAND|DIRT)|CLIFF|EARTH|SOIL", re.I)

def matrix_for(node):
    m = np.eye(4, dtype=np.float64)
    e = node.find("c:matrix", NS)
    if e is not None and e.text:
        v = np.fromstring(e.text, sep=" ")
        if v.size == 16:
            return v.reshape((4,4)).T
    # COLLADA transform elements are applied in document order.
    for e in list(node):
        tag = e.tag.rsplit("}",1)[-1]
        if not e.text:
            continue
        v = np.fromstring(e.text, sep=" ")
        t = np.eye(4)
        if tag == "translate" and v.size >= 3:
            t[:3,3] = v[:3]
        elif tag == "scale" and v.size >= 3:
            t[0,0],t[1,1],t[2,2] = v[:3]
        elif tag == "rotate" and v.size >= 4:
            axis = v[:3]; n = np.linalg.norm(axis)
            if n:
                x,y,z = axis/n; a = math.radians(v[3]); c=math.cos(a); s=math.sin(a); q=1-c
                t[:3,:3] = [[c+x*x*q,x*y*q-z*s,x*z*q+y*s],
                            [y*x*q+z*s,c+y*y*q,y*z*q-x*s],
                            [z*x*q-y*s,z*y*q+x*s,c+z*z*q]]
        m = m @ t
    return m

def parse_geometry(g):
    mesh = g.find("c:mesh", NS)
    if mesh is None: return None
    pos = None
    for src in mesh.findall("c:source", NS):
        arr = src.find("c:float_array", NS)
        if arr is not None and arr.text and "position" in src.attrib.get("id","").lower():
            vals = np.fromstring(arr.text, sep=" ", dtype=np.float64)
            if vals.size % 3 == 0: pos = vals.reshape((-1,3))
            break
    if pos is None: return None
    vertices = {}
    ve = mesh.find("c:vertices", NS)
    if ve is not None:
        for inp in ve.findall("c:input", NS):
            if inp.attrib.get("semantic") == "POSITION":
                vertices[ve.attrib.get("id")] = inp.attrib.get("source","").lstrip("#")
    source_pos_id = None
    for src in mesh.findall("c:source", NS):
        if "position" in src.attrib.get("id","").lower():
            source_pos_id = src.attrib["id"]; break
    tri_count = 0; symbols=[]
    for prim in list(mesh):
        kind=prim.tag.rsplit("}",1)[-1]
        if kind not in ("triangles","polylist","polygons"): continue
        symbol=prim.attrib.get("material","")
        if symbol and symbol not in symbols: symbols.append(symbol)
        ins=prim.findall("c:input",NS)
        stride=max([int(i.attrib.get("offset","0")) for i in ins]+[0])+1
        vertex_offset=None
        for i in ins:
            if i.attrib.get("semantic")=="VERTEX":
                vertex_offset=int(i.attrib.get("offset","0"))
        if vertex_offset is None: continue
        if kind=="triangles":
            for p in prim.findall("c:p",NS):
                if p.text:
                    tri_count += len(np.fromstring(p.text,sep=" ",dtype=np.int64))//(stride*3)
        elif kind=="polylist":
            p=prim.find("c:p",NS); vc=prim.find("c:vcount",NS)
            if p is not None and p.text and vc is not None and vc.text:
                counts=np.fromstring(vc.text,sep=" ",dtype=np.int64)
                tri_count += int(np.maximum(counts-2,0).sum())
        else:
            for p in prim.findall("c:p",NS):
                if p.text:
                    n=len(np.fromstring(p.text,sep=" ",dtype=np.int64))//stride
                    tri_count += max(0,n-2)
    return {"id":g.attrib.get("id",""),"name":g.attrib.get("name",""),"positions":pos,
            "triangles":int(tri_count),"material_symbols":symbols}

def node_instances(node, parent, group, geoms, rows):
    world = parent @ matrix_for(node)
    name = node.attrib.get("name") or node.attrib.get("id") or ""
    for inst in node.findall("c:instance_geometry",NS):
        gid=inst.attrib.get("url","").lstrip("#"); g=geoms.get(gid)
        if g is None: continue
        p=g["positions"]
        worldp=p @ world[:3,:3].T + world[:3,3]
        lo=worldp.min(axis=0); hi=worldp.max(axis=0); dims=hi-lo
        footprint=float(dims[0]*dims[1])
        node_name=name; geom_name=g["name"]
        mats=[]
        for im in inst.findall("c:bind_material/c:technique_common/c:instance_material",NS):
            target=im.attrib.get("target","").lstrip("#")
            if target and target not in mats: mats.append(target)
        sym=" ".join(g["material_symbols"]+mats)
        label=f"{node_name} {geom_name} {gid}"
        name_hit=bool(GROUND_WORDS.search(label))
        mat_hit=bool(GROUND_MATERIALS.search(sym))
        # Broad candidate flag: terrain-like naming/material OR substantial,
        # relatively thin horizontal mesh. This is discovery, not proof.
        aspect=float(dims[2]/max(dims[0],dims[1],1e-9))
        broad=(footprint>=100 and dims[2]<=max(dims[0],dims[1])*0.45 and g["triangles"]>=2)
        rows.append({
            "group":group,"node":node_name,"geometry_id":gid,"geometry_name":geom_name,
            "vertices":int(len(p)),"triangles":g["triangles"],
            "min_x":float(lo[0]),"min_y":float(lo[1]),"min_z":float(lo[2]),
            "max_x":float(hi[0]),"max_y":float(hi[1]),"max_z":float(hi[2]),
            "size_x":float(dims[0]),"size_y":float(dims[1]),"size_z":float(dims[2]),
            "xy_footprint":footprint,"vertical_aspect":aspect,
            "name_terrain_hit":name_hit,"material_terrain_hit":mat_hit,
            "broad_surface_candidate":broad,
            "material_symbols":";".join(g["material_symbols"]),
            "bound_materials":";".join(mats)
        })
    for child in node.findall("c:node",NS):
        node_instances(child,world,group,geoms,rows)

def audit(path, group):
    root=ET.parse(path).getroot()
    geoms={}
    for g in root.findall(".//c:library_geometries/c:geometry",NS):
        info=parse_geometry(g)
        if info is not None: geoms[info["id"]]=info
    rows=[]
    for scene in root.findall(".//c:library_visual_scenes/c:visual_scene",NS):
        for node in scene.findall("c:node",NS):
            node_instances(node,np.eye(4),group,geoms,rows)
    return geoms,rows

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--source-dir",type=Path,default=Path("Canyon03"))
    ap.add_argument("--output-dir",type=Path,default=Path("reports/canyon03-geometry-audit"))
    a=ap.parse_args(); a.output_dir.mkdir(parents=True,exist_ok=True)
    allrows=[]; file_summaries=[]; failures=[]
    for group in GROUPS:
        path=a.source_dir/group/"PalmontCity.dae"
        if not path.is_file():
            failures.append("missing "+str(path)); continue
        geoms,rows=audit(path,group); allrows.extend(rows)
        file_summaries.append({"group":group,"geometry_blocks":len(geoms),"instances":len(rows),
                               "named_or_material_surface_hits":sum(r["name_terrain_hit"] or r["material_terrain_hit"] for r in rows),
                               "broad_surface_candidates":sum(r["broad_surface_candidate"] for r in rows)})
    allrows.sort(key=lambda r:(r["xy_footprint"],r["triangles"]),reverse=True)
    fields=list(allrows[0].keys()) if allrows else []
    with (a.output_dir/"all_geometry_instances.csv").open("w",newline="",encoding="utf-8") as f:
        w=csv.DictWriter(f,fieldnames=fields); w.writeheader(); w.writerows(allrows)
    candidates=[r for r in allrows if r["name_terrain_hit"] or r["material_terrain_hit"] or r["broad_surface_candidate"]]
    report={"source":"Canyon03 original COLLADA source groups","coordinate_basis":"original source coordinates, Z-up",
            "groups":file_summaries,"total_instances":len(allrows),"candidate_count":len(candidates),
            "candidate_instances":candidates,"largest_horizontal_instances":allrows[:150],
            "failures":failures}
    (a.output_dir/"geometry_audit.json").write_text(json.dumps(report,indent=2,default=lambda value: value.item() if hasattr(value, "item") else str(value)),encoding="utf-8")
    print(json.dumps({k:v for k,v in report.items() if k not in ("candidate_instances","largest_horizontal_instances")},indent=2,default=lambda value: value.item() if hasattr(value, "item") else str(value)))
    print("TOP_SURFACE_CANDIDATES")
    for r in candidates[:100]:
        print(f'{r["group"]}\t{r["node"]}\t{r["geometry_name"]}\t{r["triangles"]} tri\tXY={r["xy_footprint"]:.1f}\tZ={r["size_z"]:.1f}\t{r["material_symbols"]}')
    if failures: raise SystemExit(1)

if __name__=="__main__": main()

# Trigger the first full geometry coverage run after adding the workflow.
