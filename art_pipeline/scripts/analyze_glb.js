const fs = require("fs");

if (process.argv.length < 3) {
  throw new Error("Usage: analyze_glb.js <file.glb>");
}

const path = process.argv[2];
const buffer = fs.readFileSync(path);
const jsonChunkLength = buffer.readUInt32LE(12);
const jsonChunkType = buffer.readUInt32LE(16);
if (jsonChunkType !== 0x4e4f534a) {
  throw new Error("GLB JSON chunk missing");
}
const document = JSON.parse(buffer.subarray(20, 20 + jsonChunkLength).toString("utf8").replace(/\0+$/, ""));
const accessors = document.accessors || [];
let triangles = 0;
const meshTriangles = (document.meshes || []).map((mesh, index) => {
  let count = 0;
  for (const primitive of mesh.primitives || []) {
    if (primitive.indices != null) {
      count += Math.floor((accessors[primitive.indices].count || 0) / 3);
    } else if (primitive.attributes && primitive.attributes.POSITION != null) {
      count += Math.floor((accessors[primitive.attributes.POSITION].count || 0) / 3);
    }
  }
  triangles += count;
  return { mesh: index, name: mesh.name || "", triangles: count };
});
console.log(JSON.stringify({
  file: path,
  bytes: buffer.length,
  meshes: (document.meshes || []).length,
  nodes: (document.nodes || []).length,
  materials: (document.materials || []).map((material) => material.name || ""),
  triangles,
  meshTriangles,
  externalTextures: (document.images || []).filter((image) => image.uri).map((image) => image.uri),
}, null, 2));
