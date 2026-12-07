// Loads onnxruntime-node once. onnxruntime-common turns float16 data into a Float16Array when
// the JS engine has one, but the native binding (Node-API) cannot read Float16Array and sees
// zero bytes. Keep float16 tensors on Uint16Array (raw halves), which the binding understands.
const path = require('path');

let ort = null;
function load() {
  if (ort) return ort;
  ort = require('onnxruntime-node');
  try {
    const dir = path.dirname(require.resolve('onnxruntime-common'));
    const mapping = require(path.join(dir, 'tensor-impl-type-mapping.js'));
    mapping.checkTypedArray();
    mapping.NUMERIC_TENSOR_TYPE_TO_TYPEDARRAY_MAP.set('float16', Uint16Array);
    if (typeof Float16Array === 'function') mapping.NUMERIC_TENSOR_TYPEDARRAY_TO_TYPE_MAP.delete(Float16Array);
  } catch {}
  return ort;
}

module.exports = { load };
