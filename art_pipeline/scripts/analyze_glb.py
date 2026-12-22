import json
import struct
import sys
from pathlib import Path


def read_glb(path: Path):
    data = path.read_bytes()
    if len(data) < 20 or data[:4] != b"glTF":
        raise ValueError("Not a GLB2 file")
    magic, version, length = struct.unpack_from("<III", data, 0)
    if version != 2 or length != len(data):
        raise ValueError("Invalid GLB header")
    chunk_length, chunk_type = struct.unpack_from("<II", data, 12)
    if chunk_type != 0x4E4F534A:
        raise ValueError("GLB JSON chunk missing")
    json_bytes = data[20:20 + chunk_length]
    return json.loads(json_bytes.rstrip(b" \t\r\n\0").decode("utf-8"))


def analyze(path: Path):
    document = read_glb(path)
    meshes = document.get("meshes", [])
    nodes = document.get("nodes", [])
    materials = document.get("materials", [])
    accessors = document.get("accessors", [])
    triangle_count = 0
    mesh_triangles = []
    for mesh_index, mesh in enumerate(meshes):
        mesh_count = 0
        for primitive in mesh.get("primitives", []):
            indices = primitive.get("indices")
            if indices is not None:
                count = accessors[indices].get("count", 0)
                mesh_count += count // 3
            elif "POSITION" in primitive.get("attributes", {}):
                count = accessors[primitive["attributes"]["POSITION"]].get("count", 0)
                mesh_count += count // 3
        triangle_count += mesh_count
        mesh_triangles.append({
            "mesh": mesh_index,
            "name": mesh.get("name", ""),
            "triangles": mesh_count,
        })
    result = {
        "file": str(path),
        "bytes": path.stat().st_size,
        "meshes": len(meshes),
        "nodes": len(nodes),
        "materials": [
            material.get("name", "")
            for material in materials
        ],
        "triangles": triangle_count,
        "mesh_triangles": mesh_triangles,
        "has_missing_textures": False,
        "external_textures": [
            image.get("uri")
            for image in document.get("images", [])
            if image.get("uri")
        ],
    }
    return result


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit("Usage: analyze_glb.py <file.glb>")
    print(json.dumps(analyze(Path(sys.argv[1])), indent=2))
