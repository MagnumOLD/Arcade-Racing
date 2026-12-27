#!/usr/bin/env python3
"""Generate conservative Canyon_03 ground patches from authored vegetation roots.

XTu COLLADA matrices contain world-space root pivots and elevations. Delaunay
triangles are retained only when all three edges are short enough and their
measured grade is plausible. Unsupported gaps are deliberately left open.
"""
from __future__ import annotations
import argparse, json
from pathlib import Path
import xml.etree.ElementTree as ET
import numpy as np
from scipy.spatial import Delaunay

NS={"c":"http://www.collada.org/2005/11/COLLADASchema"}

def read_roots(path: Path):
    root=ET.parse(path).getroot()
    points=[]
    for node in root.findall(".//c:visual_scene/c:node",NS):
        matrix=node.find("c:matrix",NS)
        if matrix is None:
            continue
        values=np.fromstring(matrix.text or "",sep=" ")
        if values.size==16:
            # Source manifest confirms row-major MatrixF serialization.
            points.append([values[3],values[7],values[11]])
    points=np.asarray(points,dtype=np.float64)
    if len(points)<4:
        raise RuntimeError(f"Only {len(points)} vegetation pivots found")
    xy=np.round(points[:,:2],3)
    unique,inverse=np.unique(xy,axis=0,return_inverse=True)
    elevation=np.array([np.median(points[inverse==i,2]) for i in range(len(unique))])
    return np.column_stack([unique,elevation]),len(points)

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--x-tu-dae",required=True)
    parser.add_argument("--output-dir",required=True)
    parser.add_argument("--max-edge",type=float,default=60.0)
    parser.add_argument("--max-grade",type=float,default=1.2)
    parser.add_argument("--environment-y-offset",type=float,default=148.0)
    args=parser.parse_args()
    output=Path(args.output_dir)
    output.mkdir(parents=True,exist_ok=True)
    points,root_count=read_roots(Path(args.x_tu_dae))
    xy=points[:,:2]
    elevation=points[:,2]
    simplices=Delaunay(xy).simplices
    triangle_xy=xy[simplices]
    triangle_z=elevation[simplices]
    keep=np.ones(len(simplices),dtype=bool)
    for first,second in ((0,1),(1,2),(2,0)):
        distance=np.linalg.norm(triangle_xy[:,first]-triangle_xy[:,second],axis=1)
        rise=np.abs(triangle_z[:,first]-triangle_z[:,second])
        keep &= (distance<=args.max_edge)&(rise/np.maximum(distance,1e-6)<=args.max_grade)
    faces=simplices[keep]
    if len(faces)==0:
        raise RuntimeError("No plausible terrain triangles survived constraints")
    used=np.unique(faces)
    remap=np.full(len(points),-1,dtype=np.int64)
    remap[used]=np.arange(len(used))
    faces=remap[faces]
    source=points[used]
    vertices=np.column_stack([source[:,0],source[:,2]+args.environment_y_offset,-source[:,1]])
    normals=np.zeros_like(vertices)
    for face in faces:
        normal=np.cross(vertices[face[1]]-vertices[face[0]],vertices[face[2]]-vertices[face[0]])
        if normal[1]<0:
            normal=-normal
        for index in face:
            normals[index]+=normal
    normals/=np.maximum(np.linalg.norm(normals,axis=1)[:,None],1e-9)
    fixed_faces=[]
    for face in faces:
        normal=np.cross(vertices[face[1]]-vertices[face[0]],vertices[face[2]]-vertices[face[0]])
        fixed_faces.append(face if normal[1]>=0 else face[[0,2,1]])
    faces=np.asarray(fixed_faces)
    obj=output/"Canyon03_ProceduralGround.obj"
    mtl=output/"Canyon03_ProceduralGround.mtl"
    mtl.write_text("newmtl CanyonGround\nKa 0.35 0.35 0.35\nKd 1.0 1.0 1.0\nKs 0.02 0.02 0.02\nNs 8\nd 1.0\nmap_Kd ../TN/0x3074C533_ORG_EARTH_SOIL_01_D.dds\n")
    with obj.open("w") as stream:
        stream.write("mtllib Canyon03_ProceduralGround.mtl\nusemtl CanyonGround\n")
        for vertex in vertices:
            stream.write("v %.5f %.5f %.5f\n"%tuple(vertex))
        for vertex in vertices:
            stream.write("vt %.6f %.6f\n"%(vertex[0]/28.0,-vertex[2]/28.0))
        for normal in normals:
            stream.write("vn %.6f %.6f %.6f\n"%tuple(normal))
        for face in faces:
            ids=face+1
            stream.write("f "+" ".join(f"{index}/{index}/{index}" for index in ids)+"\n")
    report={
        "source":"Canyon03/XTu/PalmontCity.dae original COLLADA node matrices",
        "root_nodes_with_matrix":int(root_count),
        "unique_xy_roots":int(len(points)),
        "used_root_points":int(len(used)),
        "root_point_coverage_ratio":float(len(used)/len(points)),
        "vertices":int(len(vertices)),
        "triangles":int(len(faces)),
        "max_edge_m":args.max_edge,
        "max_grade_rise_run":args.max_grade,
        "godot_y_offset_m":args.environment_y_offset,
        "source_xy_bounds":[xy.min(0).tolist(),xy.max(0).tolist()],
        "source_elevation_bounds_m":[float(elevation.min()),float(elevation.max())],
        "method":"Delaunay triangulation of original vegetation root pivots; faces filtered by maximum edge length and measured grade; no extrapolation",
        "limitations":"Procedural terrain patches inferred from original root elevations, not an original heightmap. Unsupported gaps and steep/ambiguous areas remain open."
    }
    (output/"procedural-ground-report.json").write_text(json.dumps(report,indent=2)+"\n")
    print(json.dumps(report,indent=2))

if __name__=="__main__":
    main()
