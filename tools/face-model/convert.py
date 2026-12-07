"""AuraFace-v1 (glintr100.onnx) → Core ML.

GitHub Actions'ın Mac makinesinde çalışır (coremltools Windows'ta yok).
Çıktı: AuraFace.mlpackage (float16). Girdi 112x112 RGB yüz görüntüsü,
çıktı 512 boyutlu yüz vektörü. Sonunda ONNX ile Core ML aynı sonucu veriyor mu
diye kontrol eder; benzerlik düşükse hata verip durur.
"""

import sys

import numpy as np
import onnx
import onnxruntime as ort
import torch
import coremltools as ct
from onnx2torch import convert
from PIL import Image

src = sys.argv[1]
out = sys.argv[2]

model = onnx.load(src)
first_ops = [n.op_type for n in model.graph.node[:8]]
inp = model.graph.input[0]
dims = [d.dim_value for d in inp.type.tensor_type.shape.dim]
print("girdi:", inp.name, dims, "ilk düğümler:", first_ops)

# insightface kuralı: model normalizasyonu kendi içinde yapıyorsa (Sub/Mul ile
# başlıyorsa) ham piksel verilir, yapmıyorsa (x - 127.5) / 127.5.
if "Sub" in first_ops or "Mul" in first_ops:
    mean, std = 0.0, 1.0
else:
    mean, std = 127.5, 127.5
print("normalizasyon: mean", mean, "std", std)

torch_model = convert(model).eval()
example = torch.rand(1, 3, 112, 112)
traced = torch.jit.trace(torch_model, example)

mlmodel = ct.convert(
    traced,
    inputs=[ct.ImageType(
        name="image",
        shape=(1, 3, 112, 112),
        scale=1.0 / std,
        bias=[-mean / std] * 3,
        color_layout=ct.colorlayout.RGB,
    )],
    outputs=[ct.TensorType(name="embedding")],
    convert_to="mlprogram",
    compute_precision=ct.precision.FLOAT16,
    minimum_deployment_target=ct.target.iOS17,
)
mlmodel.author = "fal (AuraFace-v1), Apache-2.0"
mlmodel.short_description = "112x112 RGB yüz → 512 boyutlu yüz vektörü"
mlmodel.save(out)

# Doğrulama: aynı görüntüde ONNX ve Core ML vektörleri neredeyse aynı olmalı.
rng = np.random.default_rng(0)
sess = ort.InferenceSession(src, providers=["CPUExecutionProvider"])
worst = 1.0
for _ in range(5):
    pixels = rng.integers(0, 256, size=(112, 112, 3), dtype=np.uint8)
    x = (pixels.astype(np.float32) - mean) / std
    x = np.transpose(x, (2, 0, 1))[None]
    ref = sess.run(None, {inp.name: x})[0].ravel()
    got = np.asarray(mlmodel.predict({"image": Image.fromarray(pixels)})["embedding"]).ravel()
    cos = float(ref @ got / (np.linalg.norm(ref) * np.linalg.norm(got)))
    worst = min(worst, cos)
    print("benzerlik:", round(cos, 5), "boyut:", got.shape)

if worst < 0.99:
    print("HATA: Core ML çıktısı ONNX'ten farklı")
    sys.exit(1)
print("Doğrulama geçti, en düşük benzerlik:", round(worst, 5))
