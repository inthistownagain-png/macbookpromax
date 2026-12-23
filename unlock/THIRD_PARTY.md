# Third-party work

FaceLatch's own code uses no outside packages.

## Models

It ships three models, converted to Core ML by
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

## Animation

The spring formula in `Sources/LatchCore/Motion.swift`, and the idea of letting width and height swing at
different speeds, come from [Liquid Glass UI](https://github.com/bilalgursen/liquid-glass). Its license:

```
MIT License

Copyright (c) 2026 Bilal Abdullah Gürşen

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
