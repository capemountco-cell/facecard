import numpy as np, sys
sys.path.insert(0,'.')
import hair_tflite as tfl, tflite
import coremltools as ct
from coremltools.converters.mil import Builder as mb
from coremltools.converters.mil.mil import types

layers, inp, out, shapes = tfl.load(sys.argv[1] if len(sys.argv) > 1 else 'hair_segmenter.tflite')

def pad_of(p):  # builtin enum: SAME=0, VALID=1
    return 'same' if p == tflite.Padding.SAME else 'valid'

def relu_act(x, a):
    if a == tflite.ActivationFunctionType.RELU: return mb.relu(x=x)
    if a == tflite.ActivationFunctionType.RELU6: return mb.clip(x=x, alpha=0., beta=6.)
    assert a == 0; return x

@mb.program(input_specs=[mb.TensorSpec(shape=(1, 3, 512, 512))], opset_version=ct.target.iOS16)
def prog(image):
    rgb = mb.mul(x=image, y=np.float32(1/255.))
    zero = mb.mul(x=mb.slice_by_size(x=rgb, begin=[0,0,0,0], size=[1,1,512,512]), y=np.float32(0))
    T = {inp: mb.concat(values=[rgb, zero], axis=1)}
    pool_src = {}
    for L in layers:
        k = L['kind']; ins = L['ins']; c = L['consts']
        x = T.get(ins[0])
        if k == 'CONV_2D':
            w = np.transpose(c[1], (0, 3, 1, 2))
            y = mb.conv(x=x, weight=w, bias=c[2], strides=list(L['stride']), pad_type=pad_of(L['pad']), dilations=list(L['dil']))
            y = relu_act(y, L['act'])
        elif k == 'DEPTHWISE_CONV_2D':
            C = c[1].shape[3]
            w = np.transpose(c[1], (3, 0, 1, 2))  # [C,1,kh,kw]
            y = mb.conv(x=x, weight=w, bias=c[2], strides=list(L['stride']), pad_type=pad_of(L['pad']), dilations=list(L['dil']), groups=C)
            y = relu_act(y, L['act'])
        elif k == 'PRELU':
            y = mb.prelu(x=x, alpha=c[1].reshape(-1).astype(np.float32))
        elif k == 'ADD':
            y = relu_act(mb.add(x=x, y=T[ins[1]]), L['act'])
        elif k == 'CONCATENATION':
            y = mb.concat(values=[T[i] for i in ins], axis=1)
        elif k == 'MaxPoolingWithArgmax2D':
            y = mb.max_pool(x=x, kernel_sizes=[2, 2], strides=[2, 2], pad_type='valid')
            pool_src[L['outs'][1]] = ins[0]
        elif k == 'MaxUnpooling2D':
            ref = T[pool_src[ins[1]]]
            mx = mb.upsample_nearest_neighbor(x=mb.max_pool(x=ref, kernel_sizes=[2, 2], strides=[2, 2], pad_type='valid'), scale_factor_height=2, scale_factor_width=2)
            mask = mb.cast(x=mb.equal(x=ref, y=mx), dtype='fp32')
            up = mb.upsample_nearest_neighbor(x=x, scale_factor_height=2, scale_factor_width=2)
            y = mb.mul(x=up, y=mask)
        elif k == 'Convolution2DTransposeBias':
            w = c[1]; O, kh, kw, I = w.shape
            H, W = shapes[ins[0]][1], shapes[ins[0]][2]
            sh, sw = L['stride']
            th = max((H - 1) * sh + kh - H * sh, 0); tw = max((W - 1) * sw + kw - W * sw, 0)
            pad = [th // 2, th - th // 2, tw // 2, tw - tw // 2]
            y = mb.conv_transpose(x=x, weight=np.transpose(w, (3, 0, 1, 2)), bias=c[2], strides=[sh, sw], pad_type='custom', pad=pad,
                                  output_shape=[1, O, H * sh, W * sw])
        else:
            raise ValueError(k)
        T[L['outs'][0]] = y
    logits = T[out]
    p = mb.softmax(x=logits, axis=1)
    hair = mb.slice_by_size(x=p, begin=[0, 1, 0, 0], size=[1, 1, 512, 512], name='hair')
    return hair

model = ct.convert(prog, convert_to='mlprogram', minimum_deployment_target=ct.target.iOS16,
                   inputs=[ct.ImageType(name='image', shape=(1, 3, 512, 512), color_layout=ct.colorlayout.RGB)],
                   compute_precision=ct.precision.FLOAT16)
model.short_description = 'Hair segmentation (MediaPipe hair segmenter, Apache 2.0). Input 512x512 RGB; output hair probability.'
model.save('HairSegmenter.mlpackage')
print('saved')
