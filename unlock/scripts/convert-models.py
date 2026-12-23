"""Rebuilds Models/*.mlpackage and the golden test vectors from the original weights.

Python 3.12, torch==2.7.0, coremltools==9.0, onnx, onnx2torch, numpy<2.4
  python3 scripts/convert-models.py <Silent-Face-Anti-Spoofing checkout> <face_recognition_sface_2021dec.onnx>
"""
import importlib.util, json, pathlib, sys
import coremltools as ct, numpy as np, onnx, onnx2torch, torch

repo, sface = pathlib.Path(sys.argv[1]), sys.argv[2]
here = pathlib.Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("fas", repo / "src/model_lib/MiniFASNet.py")
fas = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fas)


class WithSoftmax(torch.nn.Module):
    def __init__(self, net):
        super().__init__()
        self.net = net

    def forward(self, x):
        return torch.softmax(self.net(x), 1)


def liveness(name, build):
    # These are old pickle checkpoints. Check their contents before loading a different copy.
    state = torch.load(repo / "resources/anti_spoof_models" / name, map_location="cpu", weights_only=False)
    net = build(conv6_kernel=(5, 5))
    net.load_state_dict({k.removeprefix("module."): v for k, v in state.items()})
    return WithSoftmax(net).eval()


def pattern(n):
    i = np.arange(n)
    return torch.tensor(((i * 37 + i // 101 * 13) % 256).astype("float32"))


models = {
    "FaceEmbedding": (onnx2torch.convert(onnx.load(sface)).eval(), 112, "embedding", ct.precision.FLOAT16),
    "LivenessNear": (liveness("2.7_80x80_MiniFASNetV2.pth", fas.MiniFASNetV2), 80, "probabilities", ct.precision.FLOAT32),
    "LivenessWide": (liveness("4_0_0_80x80_MiniFASNetV1SE.pth", fas.MiniFASNetV1SE), 80, "probabilities", ct.precision.FLOAT32),
}
golden = {}
for name, (net, side, output, precision) in models.items():
    x = pattern(3 * side * side).view(1, 3, side, side)
    with torch.no_grad():
        golden[name] = [float(f"{v:.6g}") for v in net(x)[0].tolist()]
        traced = torch.jit.trace(net, x)
    ct.convert(
        traced,
        inputs=[ct.TensorType("image", shape=x.shape, dtype=np.float32)],
        outputs=[ct.TensorType(output, dtype=np.float32)],
        minimum_deployment_target=ct.target.macOS14,
        compute_precision=precision,
    ).save(str(here / "Models" / f"{name}.mlpackage"))
(here / "Tests/LatchMacTests/Golden/golden.json").write_text(json.dumps(golden))
