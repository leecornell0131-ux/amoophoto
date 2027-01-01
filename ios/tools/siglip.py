"""SigLIP 2 (base, patch16, 224)의 사진 쪽만 Core ML로. 입력은 224×224 사진, 출력은 길이 1인 768개 값.

pip install torch==2.7.0 transformers==4.53.0 coremltools==9.0 numpy==2.2.6
python siglip.py <google/siglip2-base-patch16-224 폴더> ../App/Models/SigLIP2.mlpackage 8

https://huggingface.co/google/siglip2-base-patch16-224 (Apache 2.0, 75de2d55ec2d0b4efc50b3e9ad70dba96a7b2fa2)
"""
import sys, numpy as np, torch, coremltools as ct, coremltools.optimize.coreml as opt
from transformers import SiglipVisionModel
src, out, bits = sys.argv[1], sys.argv[2], int(sys.argv[3])

class SmallNorm(torch.nn.Module):
    """층 정규화를 16분의 1로 줄여서 한다. 결과는 같다.

    이 AI는 뒤쪽 층에서 값이 700을 넘어, 제곱해 더하면 97만쯤 된다. 뉴럴 엔진이 쓰는 fp16은 65,504까지라
    그대로 두면 아이폰에서만 값이 망가질 수 있다(맥과 시뮬레이터의 CPU 계산에서는 드러나지 않는다).
    """
    def __init__(self, norm):
        super().__init__()
        self.norm = norm
    def forward(self, x): return self.norm(x / 16)

class Print(torch.nn.Module):
    def __init__(self):
        super().__init__()
        self.net = SiglipVisionModel.from_pretrained(src, attn_implementation="eager").eval()
        for part in list(self.net.modules()):
            for name, inner in list(part.named_children()):
                if isinstance(inner, torch.nn.LayerNorm): setattr(part, name, SmallNorm(inner))
    def forward(self, photo):
        v = self.net(pixel_values=photo).pooler_output
        return v / v.norm(dim=-1, keepdim=True)

net = Print().eval()
x = torch.rand(1, 3, 224, 224) * 2 - 1
with torch.no_grad(): traced = torch.jit.trace(net, x)
ml = ct.convert(traced, convert_to="mlprogram", minimum_deployment_target=ct.target.iOS18, compute_precision=ct.precision.FLOAT16,
    inputs=[ct.ImageType(name="photo", shape=(1, 3, 224, 224), scale=1 / 127.5, bias=[-1, -1, -1], color_layout=ct.colorlayout.RGB)],
    outputs=[ct.TensorType(name="print")])
if bits < 16:
    # 채널마다 -127...127로 줄인다. 앱 용량이 절반이 된다.
    # 곱하는 층만 줄인다. 자리값(196×768)까지 맡기면 표 전체를 눈금 하나로 줄여서 결과가 눈에 띄게 달라진다.
    small = opt.OpLinearQuantizerConfig(mode="linear_symmetric", dtype="int8")
    ml = opt.linear_quantize_weights(ml, opt.OptimizationConfig(global_config=None, op_type_configs={"linear": small, "conv": small}))
ml.author = "Google (SigLIP 2), Core ML로 변환"
ml.license = "Apache-2.0"
ml.short_description = "사진 한 장을 768개 값으로 바꾼다."
ml.version = f"siglip2-b16-224-{bits}bit"
ml.save(out)
