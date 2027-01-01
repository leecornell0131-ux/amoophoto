"""AuraFace-v1(ONNX) → Core ML. 입력은 바로 세운 112×112 얼굴 그림, 출력은 512개 값.

pip install torch==2.7.0 torchvision==0.22.0 coremltools==9.0 onnx onnx2torch onnxruntime
python auraface.py glintr100.onnx ../App/Models/AuraFace.mlpackage 8

glintr100.onnx: https://huggingface.co/fal/AuraFace-v1 (sha256 a7933ea5330113b01c9b60351d8f4c33003f145d8470ac5f0e52ee2effe25c60)
"""
import sys, numpy as np, onnx, onnxruntime as ort, torch, coremltools as ct, coremltools.optimize.coreml as opt
from onnx2torch import convert
src, out, bits = sys.argv[1], sys.argv[2], int(sys.argv[3])
m = onnx.load(src); m.graph.input[0].type.tensor_type.shape.dim[0].dim_value = 1
net = convert(m).eval()
x = torch.rand(1, 3, 112, 112) * 2 - 1
with torch.no_grad(): mine = net(x).numpy()
ref = ort.InferenceSession(src).run(None, {"data": x.numpy()})[0]
print("torch vs onnx", np.abs(mine - ref).max())
traced = torch.jit.trace(net, x)
ml = ct.convert(traced, convert_to="mlprogram", minimum_deployment_target=ct.target.iOS18, compute_precision=ct.precision.FLOAT16,
    inputs=[ct.ImageType(name="face", shape=(1, 3, 112, 112), scale=1 / 127.5, bias=[-1, -1, -1], color_layout=ct.colorlayout.RGB)],
    outputs=[ct.TensorType(name="print")])
if bits < 16:
    # 채널마다 -127...127로 줄인다. 앱 용량이 절반이 된다.
    ml = opt.linear_quantize_weights(ml, opt.OptimizationConfig(global_config=opt.OpLinearQuantizerConfig(mode="linear_symmetric", dtype="int8")))
ml.author = "fal (AuraFace-v1), Core ML로 변환"
ml.license = "Apache-2.0"
ml.short_description = "바로 세운 얼굴 하나를 512개 값으로 바꾼다."
ml.version = f"auraface-v1-{bits}bit"
ml.save(out)
