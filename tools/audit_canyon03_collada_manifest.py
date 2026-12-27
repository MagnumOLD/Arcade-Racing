#!/usr/bin/env python3
"""Audit the recovered NFSC Canyon_03 COLLADA scene and register it to CTTOUGED."""
import argparse, csv, json, math, statistics, struct, sys, xml.etree.ElementTree as ET
from pathlib import Path

NS = {"c": "http://www.collada.org/2005/11/COLLADASchema"}
GROUPS = ["TN", "XTu", "Roads", "RoadMarkings", "XOs", "XOu", "XSs", "XWs", "XWu", "XSu"]
EXPECTED = {"TN":1552,"XTu":1839,"Roads":78,"RoadMarkings":19,"XOs":236,"XOu":216,"XSs":154,"XWs":179,"XWu":1435,"XSu":3}
TARGETS = ["TN_CTTOUGED_LOOKOUT_01","TN_CTTOUGED_RAMP_01","TN_CTTOUGED_ROCK_01","TN_CTTOUGED_ROCK_02","TN_CTTOUGED_ROCK_03","TN_CTTOUGED_STUMP_01","TN_CTTOUGED_STUMP_02","TN_CTTOUGED_STUMP_03","TN_CTTOUGED_STUMP_06","TN_CTTOUGED_TERRAIN_06","TN_CTTOUGED_TERRAIN_07"]

def node_matrix(node):
    m = node.find("c:matrix", NS)
    if m is not None and m.text:
        v = [float(x) for x in m.text.split()]
        if len(v) == 16:
            return v
    v = [1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1]
    t = node.find("c:translate", NS)
    if t is not None and t.text:
        xyz = [float(x) for x in t.text.split()]
        v[3],v[7],v[11] = xyz[:3]
    return v

def read_group(path, group):
    root = ET.parse(path).getroot()
    scene = root.find(".//c:library_visual_scenes/c:visual_scene", NS)
    nodes = [] if scene is None else scene.findall("c:node", NS)
    rows, missing = [], []
    for node in nodes:
        name = node.attrib.get("name") or node.attrib.get("id") or ""
        m = node_matrix(node)
        inst = node.find("c:instance_geometry", NS)
        geometry = inst.attrib.get("url","").lstrip("#") if inst is not None else ""
        materials = []
        if inst is not None:
            materials = [x.attrib.get("target","").lstrip("#") for x in inst.findall("c:bind_material/c:technique_common/c:instance_material", NS)]
        rows.append({"group":group,"node_name":name,"geometry_ref":geometry,"matrix_row_major":" ".join(f"{x:.9g}" for x in m),"source_x":m[3],"source_y":m[7],"source_z":m[11],"materials":";".join(materials)})
    for image in root.findall(".//c:library_images/c:image", NS):
        init = image.find("c:init_from", NS)
        if init is not None and init.text and not (path.parent / init.text).is_file():
            missing.append(str(path.parent / init.text))
    return rows, missing

def catseye_points(path):
    root = ET.parse(path).getroot()
    out = []
    for node in root.findall(".//c:library_visual_scenes/c:visual_scene/c:node", NS):
        name = node.attrib.get("name") or node.attrib.get("id") or ""
        if "CatsEyeOrange" in name:
            m = node_matrix(node)
            out.append((m[3],m[7],m[11]))
    return out

def percentile(values, p):
    values = sorted(values)
    pos = (len(values)-1)*p
    lo = int(pos); hi = min(lo+1,len(values)-1); f = pos-lo
    return values[lo]*(1-f)+values[hi]*f

def validate_dds_mip_chain(path):
    data = path.read_bytes()
    if len(data) < 128 or data[:4] != b"DDS ":
        return "Invalid DDS header: " + str(path)
    height, width = struct.unpack_from("<II", data, 12)
    mip_count = struct.unpack_from("<I", data, 28)[0]
    fourcc = data[84:88]
    block_bytes = {b"DXT1": 8, b"DXT3": 16, b"DXT5": 16}.get(fourcc)
    if block_bytes is None:
        return "Unsupported DDS compression " + repr(fourcc) + ": " + str(path)
    required_mips = int(math.floor(math.log2(max(width, height)))) + 1
    expected_size = 128
    for level in range(required_mips):
        w, h = max(1, width >> level), max(1, height >> level)
        expected_size += max(1, (w + 3) // 4) * max(1, (h + 3) // 4) * block_bytes
    if mip_count != required_mips or len(data) != expected_size:
        return f"Incomplete DDS mip chain: {path} declares {mip_count}/{required_mips} levels and has {len(data)}/{expected_size} bytes"
    return None


def alignment(route_audit, old_points):
    audit = json.loads(Path(route_audit).read_text(encoding="utf-8"))
    # Register the legacy environment against the original catseye placement
    # origins, not the corrected road centerline. The road surface sits below
    # the catseye origins by design; mixing those two height references would
    # contaminate the independent environment registration.
    marker_records = [
        item for item in audit.get("route_placements", [])
        if Path(item.get("shapeName", "").replace("\\\\", "/")).name.casefold()
        == "xos_catseyeorange_1a_00.dae"
    ]
    current = [
        tuple(float(value) for value in item.get("position", [])[:3])
        for item in marker_records
        if isinstance(item.get("position"), list) and len(item["position"]) >= 3
    ]
    if len(current) != 149 or len(old_points) != 149:
        raise ValueError(f"Expected 149 markers in both sources; got {len(current)} and {len(old_points)}")
    deltas=[]; xy=[]
    for p in current:
        q=min(old_points,key=lambda x:(x[0]-p[0])**2+(x[1]-p[1])**2)
        dx,dy,dz=p[0]-q[0],p[1]-q[1],p[2]-q[2]
        deltas.append((dx,dy,dz)); xy.append((dx*dx+dy*dy)**0.5)
    med=[statistics.median(v[i] for v in deltas) for i in range(3)]
    residual=[(dx*dx+dy*dy+(dz-148.0)**2)**0.5 for dx,dy,dz in deltas]
    result={"source_offset":[0.0,0.0,148.0],"godot_offset":[0.0,148.0,0.0],"matched_markers":149,"legacy_catseye_nodes":149,"median_current_minus_legacy":med,"xy_mean_m":statistics.mean(xy),"xy_p95_m":percentile(xy,.95),"xy_max_m":max(xy),"registered_3d_median_m":statistics.median(residual),"registered_3d_p95_m":percentile(residual,.95),"registered_3d_max_m":max(residual)}
    if abs(med[0])>2 or abs(med[1])>2 or abs(med[2]-148)>1 or result["xy_p95_m"]>5 or result["xy_max_m"]>5 or result["registered_3d_p95_m"]>5:
        raise ValueError("Canyon_03 to CTTOUGED coordinate registration failed: "+json.dumps(result))
    return result

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--source-dir",default="Canyon03")
    ap.add_argument("--route-audit")
    ap.add_argument("--output-dir",default="docs/resources")
    args=ap.parse_args()
    src=Path(args.source_dir); out=Path(args.output_dir); out.mkdir(parents=True,exist_ok=True)
    records=[]; groups={}; missing=[]; failures=[]
    for group in GROUPS:
        path=src/group/"PalmontCity.dae"
        if not path.is_file():
            failures.append("Missing group DAE: "+str(path)); continue
        rows, miss=read_group(path,group); records.extend(rows); missing.extend(miss)
        groups[group]={"nodes":len(rows),"geometry_instances":sum(bool(x["geometry_ref"]) for x in rows)}
        if len(rows)!=EXPECTED[group]: failures.append(f"{group}: expected {EXPECTED[group]} nodes, found {len(rows)}")
    if missing: failures.extend("Missing texture: "+x for x in missing)
    dds_files=sorted(src.rglob("*.dds"))
    invalid_dds=[error for path in dds_files if (error := validate_dds_mip_chain(path))]
    if invalid_dds: failures.extend(invalid_dds)
    targets={}
    for target in TARGETS:
        hits=[r for r in records if target.lower() in r["node_name"].lower() or target.lower() in r["geometry_ref"].lower()]
        targets[target]={"nodes":len(hits),"unique_geometry_refs":len({r["geometry_ref"] for r in hits})}
        if not hits: failures.append("Missing target asset: "+target)
    old=catseye_points(src/"XOs"/"PalmontCity.dae")
    try:
        align=alignment(args.route_audit,old) if args.route_audit else {"status":"not_checked","godot_offset":[0,148,0]}
    except Exception as exc:
        align={"status":"failed","error":str(exc)}; failures.append(str(exc))
    manifest=out/"canyon03_transform_manifest.csv"
    fields=["group","node_name","geometry_ref","matrix_row_major","source_x","source_y","source_z","materials"]
    with manifest.open("w",newline="",encoding="utf-8") as f:
        w=csv.DictWriter(f,fieldnames=fields); w.writeheader(); w.writerows(records)
    summary={"source":"BeamNG NFSC Canyon_03 COLLADA scene export","coordinate_conversion":"Source Z-up (x,y,z) to Godot Y-up (x,z,-y)","alignment":align,"groups":groups,"total_scene_nodes":len(records),"target_environment_assets":targets,"missing_texture_references":missing,"dds_mipmap_validation":{"files":len(dds_files),"valid":len(dds_files)-len(invalid_dds),"invalid":len(invalid_dds)},"failures":failures}
    (out/"canyon03_recovery_report.json").write_text(json.dumps(summary,indent=2),encoding="utf-8")
    print("CANYON03_AUDIT_SUMMARY="+json.dumps(summary))
    print("CANYON03_AUDIT_MANIFEST="+str(manifest))
    sys.exit(1 if failures else 0)

if __name__=="__main__":
    main()
