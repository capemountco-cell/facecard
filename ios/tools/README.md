# Model tools

`Facecard/Resources/HairSegmenter.mlpackage` is Google's MediaPipe hair segmenter
(Apache 2.0, https://storage.googleapis.com/mediapipe-models/image_segmenter/hair_segmenter/float32/latest/hair_segmenter.tflite)
converted to Core ML. To rebuild it (Linux or macOS, Python 3.12):

    pip install tflite coremltools numpy
    python hair_to_coreml.py hair_segmenter.tflite   # writes HairSegmenter.mlpackage

`hair_tflite.py` parses the .tflite file and also runs it in numpy, which is how the expected
masks in `FacecardTests/Fixtures/*-hair.png` were made. The unit tests check the Core ML model
against them.
