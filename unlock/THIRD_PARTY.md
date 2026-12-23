# Third-party models

FaceLatch's own code uses no outside packages. It ships three models, converted to Core ML by
`scripts/convert-models.py`. The weights are unchanged apart from storing `FaceEmbedding` in
16-bit precision and adding a softmax to the two liveness models.

| File | Original | License |
| --- | --- | --- |
| `FaceEmbedding.mlpackage` | SFace (`face_recognition_sface_2021dec.onnx`) by Yaoyao Zhong and others, from [OpenCV Zoo](https://github.com/opencv/opencv_zoo/tree/main/models/face_recognition_sface) | Apache 2.0 |
| `LivenessNear.mlpackage` | `2.7_80x80_MiniFASNetV2.pth` by Minivision, from [Silent-Face-Anti-Spoofing](https://github.com/minivision-ai/Silent-Face-Anti-Spoofing) | Apache 2.0 |
| `LivenessWide.mlpackage` | `4_0_0_80x80_MiniFASNetV1SE.pth`, same source | Apache 2.0 |

The full license text is in `Models/LICENSE-APACHE-2.0.txt` and must travel with the app.

The license covers the weights. What the models were trained on is a separate question that the
sources don't fully answer, so have a lawyer look at it before selling the app.
