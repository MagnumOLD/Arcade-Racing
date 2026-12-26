#!/usr/bin/env python3
"""Convert a 3D Studio (.3ds) mesh scene to OBJ/MTL without external packages.

Preserves named mesh objects, face material groups, per-vertex UVs and smoothing
masks. Source coordinates are intentionally left unchanged: axis conversion and
unit scaling belong to the documented Godot import transform.
"""
from __future__ import annotations
import argparse
import math
import re
import struct
from dataclasses import dataclass, field
from pathlib import Path

@dataclass
class Material:
    name: str
    diffuse: tuple[float, float, float] = (0.8, 0.8, 0.8)
    shininess: float = 0.0
    opacity: float = 1.0

@dataclass
class Mesh:
    name: str
    vertices: list[tuple[float, float, float]] = field(default_factory=list)
    uvs: list[tuple[float, float]] = field(default_factory=list)
    faces: list[tuple[int, int, int]] = field(default_factory=list)
    smoothing: list[int] = field(default_factory=list)
    face_material: list[str] = field(default_factory=list)
    mesh_matrix: tuple[float, ...] | None = None


def iter_chunks(data: bytes, start: int, end: int):
    pos = start
    while pos + 6 <= end:
        chunk_id, size = struct.unpack_from('<HI', data, pos)
        if size < 6 or pos + size > end:
            raise ValueError(f'Invalid 3DS chunk 0x{chunk_id:04x} at {pos}, size={size}')
        yield chunk_id, pos + 6, pos + size
        pos += size
    if pos != end and any(data[pos:end]):
        raise ValueError(f'Unexpected trailing bytes at {pos}')


def c_string(data: bytes, start: int, end: int):
    stop = data.find(b'\0', start, end)
    if stop < 0:
        raise ValueError('Unterminated 3DS string')
    return data[start:stop].decode('latin1', 'replace'), stop + 1


def read_color(data: bytes, start: int, end: int):
    color = None
    for cid, p, q in iter_chunks(data, start, end):
        if cid == 0x0010 and q - p >= 12:
            color = struct.unpack_from('<3f', data, p)
        elif cid in (0x0011, 0x0012) and q - p >= 3:
            color = tuple(v / 255.0 for v in data[p:p+3])
    if color is None:
        return (0.8, 0.8, 0.8)
    return tuple(max(0.0, min(1.0, float(v))) for v in color)


def parse_material(data: bytes, start: int, end: int):
    name = None
    diffuse = (0.8, 0.8, 0.8)
    shininess = 0.0
    opacity = 1.0
    for cid, p, q in iter_chunks(data, start, end):
        if cid == 0xA000:
            name, _ = c_string(data, p, q)
        elif cid == 0xA020:
            diffuse = read_color(data, p, q)
        elif cid == 0xA040:
            for pcid, pp, pq in iter_chunks(data, p, q):
                if pcid == 0x0030 and pq - pp >= 2:
                    shininess = struct.unpack_from('<H', data, pp)[0] / 100.0
                elif pcid == 0x0031 and pq - pp >= 4:
                    shininess = struct.unpack_from('<f', data, pp)[0]
        elif cid == 0xA050:
            # 3DS MAT_TRANSPARENCY stores transparency; MTL 'd' stores opacity.
            for pcid, pp, pq in iter_chunks(data, p, q):
                if pcid == 0x0030 and pq - pp >= 2:
                    opacity = 1.0 - struct.unpack_from('<H', data, pp)[0] / 100.0
                elif pcid == 0x0031 and pq - pp >= 4:
                    opacity = 1.0 - struct.unpack_from('<f', data, pp)[0]
    return Material(name or 'Material', diffuse, shininess, max(0.0, min(1.0, opacity)))


def parse_face_children(data: bytes, start: int, end: int, face_count: int):
    face_material = [''] * face_count
    smoothing = [0] * face_count
    for cid, p, q in iter_chunks(data, start, end):
        if cid == 0x4130:
            material_name, p2 = c_string(data, p, q)
            if p2 + 2 > q:
                raise ValueError('Truncated material face group')
            count = struct.unpack_from('<H', data, p2)[0]
            p2 += 2
            if p2 + count * 2 > q:
                raise ValueError('Truncated material face indices')
            for idx in struct.unpack_from('<' + 'H' * count, data, p2):
                if idx < face_count:
                    face_material[idx] = material_name
        elif cid == 0x4150:
            if q - p < face_count * 4:
                raise ValueError('Truncated smoothing group list')
            smoothing = list(struct.unpack_from('<' + 'I' * face_count, data, p))
    return face_material, smoothing


def parse_mesh(data: bytes, start: int, end: int, name: str):
    mesh = Mesh(name=name)
    for cid, p, q in iter_chunks(data, start, end):
        if cid == 0x4110:
            count = struct.unpack_from('<H', data, p)[0]
            if p + 2 + count * 12 > q:
                raise ValueError(f'{name}: truncated vertex array')
            values = struct.unpack_from('<' + 'f' * (count * 3), data, p + 2)
            mesh.vertices = [tuple(values[i:i+3]) for i in range(0, len(values), 3)]
        elif cid == 0x4140:
            count = struct.unpack_from('<H', data, p)[0]
            if p + 2 + count * 8 > q:
                raise ValueError(f'{name}: truncated UV array')
            values = struct.unpack_from('<' + 'f' * (count * 2), data, p + 2)
            mesh.uvs = [tuple(values[i:i+2]) for i in range(0, len(values), 2)]
        elif cid == 0x4120:
            count = struct.unpack_from('<H', data, p)[0]
            faces_end = p + 2 + count * 8
            if faces_end > q:
                raise ValueError(f'{name}: truncated face array')
            raw = struct.unpack_from('<' + 'H' * (count * 4), data, p + 2)
            mesh.faces = [tuple(raw[i:i+3]) for i in range(0, len(raw), 4)]
            mesh.face_material, mesh.smoothing = parse_face_children(data, faces_end, q, count)
        elif cid == 0x4160 and q - p >= 48:
            mesh.mesh_matrix = struct.unpack_from('<12f', data, p)
    if not mesh.smoothing:
        mesh.smoothing = [0] * len(mesh.faces)
    if not mesh.face_material:
        mesh.face_material = [''] * len(mesh.faces)
    if mesh.uvs and len(mesh.uvs) != len(mesh.vertices):
        raise ValueError(f'{name}: UV count {len(mesh.uvs)} != vertex count {len(mesh.vertices)}')
    for face in mesh.faces:
        if any(i >= len(mesh.vertices) for i in face):
            raise ValueError(f'{name}: face index out of range')
    return mesh


def parse_3ds(path: Path):
    data = path.read_bytes()
    if len(data) < 6 or struct.unpack_from('<H', data, 0)[0] != 0x4D4D:
        raise ValueError('Not a valid 3DS main chunk')
    materials: dict[str, Material] = {}
    meshes: list[Mesh] = []
    for root_id, root_p, root_q in iter_chunks(data, 0, len(data)):
        if root_id != 0x4D4D:
            continue
        for cid, p, q in iter_chunks(data, root_p, root_q):
            if cid != 0x3D3D:
                continue
            for ecid, ep, eq in iter_chunks(data, p, q):
                if ecid == 0xAFFF:
                    mat = parse_material(data, ep, eq)
                    materials[mat.name] = mat
                elif ecid == 0x4000:
                    object_name, mesh_start = c_string(data, ep, eq)
                    for ocid, op, oq in iter_chunks(data, mesh_start, eq):
                        if ocid == 0x4100:
                            meshes.append(parse_mesh(data, op, oq, object_name))
                            break
    return meshes, materials


def safe_name(value: str):
    value = re.sub(r'[^A-Za-z0-9_.-]+', '_', value.strip())
    return value or 'unnamed'


def sub(a, b): return (a[0]-b[0], a[1]-b[1], a[2]-b[2])
def cross(a, b): return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])
def norm(v):
    length = math.sqrt(sum(x*x for x in v))
    return (0.0, 0.0, 1.0) if length < 1e-12 else tuple(x/length for x in v)


def corner_normals(mesh: Mesh):
    face_normals=[]
    for a,b,c in mesh.faces:
        face_normals.append(norm(cross(sub(mesh.vertices[b],mesh.vertices[a]), sub(mesh.vertices[c],mesh.vertices[a]))))
    result=[]
    for fi, face in enumerate(mesh.faces):
        mask=mesh.smoothing[fi]
        for vi in face:
            if mask == 0:
                result.append(face_normals[fi])
            else:
                accum=[0.0,0.0,0.0]
                for fj, other in enumerate(mesh.faces):
                    if vi in other and (mesh.smoothing[fj] & mask):
                        for k in range(3): accum[k]+=face_normals[fj][k]
                result.append(norm(tuple(accum)))
    return result


def export_obj(meshes, materials, output: Path, flip_v: bool=False):
    output.parent.mkdir(parents=True, exist_ok=True)
    mtl_path=output.with_suffix('.mtl')
    mat_names={name:safe_name(name) for name in materials}
    for mesh in meshes:
        for name in mesh.face_material:
            if name and name not in materials:
                materials[name]=Material(name)
                mat_names[name]=safe_name(name)
    with mtl_path.open('w', encoding='utf-8', newline='\n') as f:
        f.write('# Generated from 3DS. Texture maps were not present in the source 3DS material chunks.\n')
        for name, mat in materials.items():
            f.write(f'newmtl {mat_names[name]}\n')
            f.write('Ka 0.000000 0.000000 0.000000\n')
            f.write('Kd %.6f %.6f %.6f\n' % mat.diffuse)
            f.write('Ks 0.100000 0.100000 0.100000\n')
            f.write(f'Ns {max(1.0, mat.shininess*100.0):.3f}\n')
            f.write(f'd {mat.opacity:.6f}\n\n')
    with output.open('w', encoding='utf-8', newline='\n') as f:
        f.write(f'# Converted from {output.stem}.3ds; source axes/units preserved.\n')
        f.write(f'mtllib {mtl_path.name}\n')
        v_offset=0; vt_offset=0; vn_offset=0
        for mesh in meshes:
            f.write(f'\no {safe_name(mesh.name)}\n')
            for x,y,z in mesh.vertices: f.write(f'v {x:.9g} {y:.9g} {z:.9g}\n')
            for u,v in mesh.uvs:
                if flip_v: v=1.0-v
                f.write(f'vt {u:.9g} {v:.9g}\n')
            normals=corner_normals(mesh)
            for x,y,z in normals: f.write(f'vn {x:.9g} {y:.9g} {z:.9g}\n')
            current=None
            for fi, face in enumerate(mesh.faces):
                mat=mat_names.get(mesh.face_material[fi], '')
                if mat != current:
                    if mat: f.write(f'usemtl {mat}\n')
                    current=mat
                parts=[]
                for corner, vi in enumerate(face):
                    v_idx=v_offset+vi+1
                    if mesh.uvs:
                        vt_idx=vt_offset+vi+1
                        vn_idx=vn_offset+fi*3+corner+1
                        parts.append(f'{v_idx}/{vt_idx}/{vn_idx}')
                    else:
                        vn_idx=vn_offset+fi*3+corner+1
                        parts.append(f'{v_idx}//{vn_idx}')
                f.write('f ' + ' '.join(parts) + '\n')
            v_offset += len(mesh.vertices)
            vt_offset += len(mesh.uvs)
            vn_offset += len(normals)
    return sum(len(m.vertices) for m in meshes), sum(len(m.faces) for m in meshes), sum(len(m.uvs) for m in meshes)


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('input', type=Path)
    ap.add_argument('output', type=Path, help='Output .obj path')
    ap.add_argument('--flip-v', action='store_true', help='Flip V texture coordinate')
    args=ap.parse_args()
    meshes, materials=parse_3ds(args.input)
    verts,faces,uvs=export_obj(meshes,materials,args.output,args.flip_v)
    print(f'objects={len(meshes)} vertices={verts} faces={faces} uv={uvs} materials={len(materials)}')
    print(f'OBJ: {args.output}\nMTL: {args.output.with_suffix(".mtl")}')

if __name__ == '__main__':
    main()
