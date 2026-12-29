#!/usr/bin/env python3
"""Reconstruct missing Canyon_03 ground from original authored source anchors.

The original Canyon03 source does not contain a complete heightfield. This
builder triangulates the original XTu vegetation root elevations together
with the outer boundary vertices of the original Roads COLLADA meshes.
The original TN terrain/cliff geometry remains separately instantiated.
"""
from __future__ import annotations
import argparse, json
from pathlib import Path
import xml.etree.ElementTree as ET
import numpy as np
from scipy.spatial import Delaunay
from audit_canyon03_geometry_coverage import audit as audit_collada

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
            points.append([values[3],values[7],values[11]])
    points=np.asarray(points,dtype=np.float64)
    if len(points)<4:
        raise RuntimeError(f"Only {len(points)} vegetation pivots found")
    xy=np.round(points[:,:2],3)
    unique,inverse=np.unique(xy,axis=0,return_inverse=True)
    elevation=np.array([np.median(points[inverse==i,2]) for i in range(len(unique))])
    return np.column_stack([unique,elevation]),len(points)

def read_road_boundary(path: Path):
    _,_,_,_,road_batches=audit_collada(path,"Roads")
    if not road_batches:
        raise RuntimeError(f"No road triangles found in original Roads COLLADA: {path}")
    edge_counts={}
    for batch in road_batches:
        triangles=np.round(batch["triangles"],3)
        for tri in triangles:
            for i,j in ((0,1),(1,2),(2,0)):
                a=tuple(float(v) for v in tri[i])
                b=tuple(float(v) for v in tri[j])
                if a==b:
                    continue
                edge=tuple(sorted((a,b)))
                edge_counts[edge]=edge_counts.get(edge,0)+1
    boundary=[]
    for edge,count in edge_counts.items():
        if count==1:
            boundary.extend(edge)
    if not boundary:
        raise RuntimeError("Could not derive outer boundary vertices from original Roads meshes")
    boundary=np.unique(np.asarray(boundary,dtype=np.float64),axis=0)
    return boundary,len(road_batches),sum(1 for count in edge_counts.values() if count==1)

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--x-tu-dae",required=True)
    parser.add_argument("--roads-dae",required=True)
    parser.add_argument("--output-dir",required=True)
    parser.add_argument("--max-edge",type=float,default=80.0)
    parser.add_argument("--max-grade",type=float,default=1.5)
    parser.add_argument("--environment-y-offset",type=float,default=148.0)
    parser.add_argument("--road-edge-z-offset",type=float,default=0.869822)
    parser.add_argument("--surface-drop",type=float,default=0.15)
    args=parser.parse_args()
    output=Path(args.output_dir)
    output.mkdir(parents=True,exist_ok=True)

    roots,root_count=read_roots(Path(args.x_tu_dae))
    road_boundary,road_mesh_nodes,road_boundary_edges=read_road_boundary(Path(args.roads_dae))
    road_boundary[:,2]+=args.road_edge_z_offset

    source_points=np.vstack([roots,road_boundary])
    xy=np.round(source_points[:,:2],3)
    elevation=source_points[:,2]
    unique,inverse=np.unique(xy,axis=0,return_inverse=True)
    z=np.array([np.median(elevation[inverse==i]) for i in range(len(unique))])
    if len(unique)<4:
        raise RuntimeError(f"Only {len(unique)} unique ground anchor points found")

    simplices=Delaunay(unique).simplices
    triangle_xy=unique[simplices]
    triangle_z=z[simplices]
    keep=np.ones(len(simplices),dtype=bool)
    for first,second in ((0,1),(1,2),(2,0)):
        distance=np.linalg.norm(triangle_xy[:,first]-triangle_xy[:,second],axis=1)
        rise=np.abs(triangle_z[:,first]-triangle_z[:,second])
        keep &= (distance<=args.max_edge)&(rise/np.maximum(distance,1e-6)<=args.max_grade)
    faces=simplices[keep]
    if len(faces)==0:
        raise RuntimeError("No plausible terrain triangles survived constraints")
    used=np.unique(faces)
    remap=np.full(len(unique),-1,dtype=np.int64)
    remap[used]=np.arange(len(used))
    faces=remap[faces]
    source=unique[used]
    source_z=z[used]-args.surface_drop
    vertices=np.column_stack([source[:,0],source_z+args.environment_y_offset,-source[:,1]])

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
        "source":"Original Canyon03 XTu COLLADA root pivots + outer boundary vertices from original Roads COLLADA meshes",
        "original_tn_geometry":"Preserved separately in the Godot scene; not replaced by this reconstruction",
        "root_nodes_with_matrix":int(root_count),
        "unique_vegetation_root_points":int(len(roots)),
        "original_road_mesh_nodes":int(road_mesh_nodes),
        "original_road_boundary_edges":int(road_boundary_edges),
        "original_road_boundary_points":int(len(road_boundary)),
        "unique_combined_anchor_points":int(len(unique)),
        "used_anchor_points":int(len(used)),
        "anchor_point_coverage_ratio":float(len(used)/len(unique)),
        "vertices":int(len(vertices)),
        "triangles":int(len(faces)),
        "max_edge_m":args.max_edge,
        "max_grade_rise_run":args.max_grade,
        "road_edge_z_offset_m":args.road_edge_z_offset,
        "surface_drop_m":args.surface_drop,
        "godot_y_offset_m":args.environment_y_offset,
        "source_xy_bounds":[unique.min(0).tolist(),unique.max(0).tolist()],
        "source_elevation_bounds_m":[float(elevation.min()),float(elevation.max())],
        "method":"Delaunay triangulation of original vegetation root pivots and original road outer-boundary vertices; triangles filtered by maximum edge length and measured grade; no extrapolation",
        "limitations":"Reconstructed ground, not an original Canyon03 heightfield. It uses only measured source anchors, leaves unsupported gaps open, and remains separate from the original TN terrain/cliff meshes."
    }
    (output/"procedural-ground-report.json").write_text(json.dumps(report,indent=2)+"\n")
    print(json.dumps(report,indent=2))

if __name__=="__main__":
    main()
