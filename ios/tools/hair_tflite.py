"""Parse the MediaPipe hair segmenter (.tflite) into a simple layer list, run it in numpy,
and build the same graph as a Core ML program."""
import numpy as np, tflite, struct

BO = tflite.BuiltinOperator
NAMES = {v: k for k, v in BO.__dict__.items() if not k.startswith('_')}


def load(path):
    buf = open(path, 'rb').read()
    m = tflite.Model.GetRootAsModel(buf, 0)
    g = m.Subgraphs(0)

    def tensor_data(i):
        t = g.Tensors(i)
        b = m.Buffers(t.Buffer())
        if b.DataLength() == 0:
            return None
        assert t.Type() == tflite.TensorType.FLOAT32, t.Type()
        return np.frombuffer(b.DataAsNumpy().tobytes(), dtype=np.float32).reshape(t.ShapeAsNumpy())

    layers = []
    for j in range(g.OperatorsLength()):
        op = g.Operators(j)
        oc = m.OperatorCodes(op.OpcodeIndex())
        kind = oc.CustomCode().decode() if oc.CustomCode() else NAMES[max(oc.BuiltinCode(), oc.DeprecatedBuiltinCode())]
        ins = [op.Inputs(k) for k in range(op.InputsLength())]
        outs = [op.Outputs(k) for k in range(op.OutputsLength())]
        L = dict(kind=kind, ins=[i for i in ins], outs=outs, consts={})
        for k, i in enumerate(ins):
            if i >= 0:
                d = tensor_data(i)
                if d is not None:
                    L['consts'][k] = d
        opt = op.BuiltinOptions()
        if kind in ('CONV_2D', 'DEPTHWISE_CONV_2D'):
            o = tflite.Conv2DOptions() if kind == 'CONV_2D' else tflite.DepthwiseConv2DOptions()
            o.Init(opt.Bytes, opt.Pos)
            L.update(stride=(o.StrideH(), o.StrideW()), pad=o.Padding(), act=o.FusedActivationFunction())
            if kind == 'DEPTHWISE_CONV_2D':
                L['mult'] = o.DepthMultiplier()
            L['dil'] = (o.DilationHFactor(), o.DilationWFactor())
        elif kind == 'ADD':
            o = tflite.AddOptions(); o.Init(opt.Bytes, opt.Pos)
            L['act'] = o.FusedActivationFunction()
        elif kind == 'CONCATENATION':
            o = tflite.ConcatenationOptions(); o.Init(opt.Bytes, opt.Pos)
            L['axis'] = o.Axis(); L['act'] = o.FusedActivationFunction()
        elif kind in ('MaxPoolingWithArgmax2D', 'MaxUnpooling2D'):
            c = op.CustomOptionsAsNumpy().tobytes()
            pad, sw, sh, fw, fh = struct.unpack('<5i', c[:20])
            L.update(pad=pad, stride=(sh, sw), filt=(fh, fw))
        elif kind == 'Convolution2DTransposeBias':
            c = op.CustomOptionsAsNumpy().tobytes()
            pad, sw, sh = struct.unpack('<3i', c[:12])
            L.update(pad=pad, stride=(sh, sw))
        layers.append(L)
    shapes = {i: g.Tensors(i).ShapeAsNumpy().tolist() for i in range(g.TensorsLength())}
    return layers, g.Inputs(0), g.Outputs(0), shapes


# ---------- numpy reference (NHWC, batch 1) ----------

def _pad_same(n, k, s):
    out = -(-n // s)
    total = max((out - 1) * s + k - n, 0)
    return total // 2, total - total // 2


def conv(x, w, b, stride, pad, depthwise=False, dil=(1, 1)):
    # x HWC; w [O,kh,kw,I] or depthwise [1,kh,kw,C]
    H, W, C = x.shape
    kh, kw = w.shape[1], w.shape[2]
    sh, sw = stride
    dh, dw = dil
    ekh, ekw = (kh - 1) * dh + 1, (kw - 1) * dw + 1
    if pad == tflite.Padding.SAME:
        ph = _pad_same(H, ekh, sh); pw = _pad_same(W, ekw, sw)
    else:
        ph = pw = (0, 0)
    xp = np.pad(x, (ph, pw, (0, 0)))
    oh = (xp.shape[0] - ekh) // sh + 1; ow = (xp.shape[1] - ekw) // sw + 1
    if depthwise:
        out = np.zeros((oh, ow, C), np.float32)
        for i in range(kh):
            for j in range(kw):
                out += xp[i * dh:i * dh + sh * oh:sh, j * dw:j * dw + sw * ow:sw, :] * w[0, i, j, :]
    else:
        out = np.zeros((oh, ow, w.shape[0]), np.float32)
        for i in range(kh):
            for j in range(kw):
                out += xp[i * dh:i * dh + sh * oh:sh, j * dw:j * dw + sw * ow:sw, :] @ w[:, i, j, :].T
    return out + b


def conv_transpose_same(x, w, b, stride):
    # w [O,kh,kw,I]; TF SAME: out = in*stride
    H, W, C = x.shape
    O, kh, kw, _ = w.shape
    sh, sw = stride
    full = np.zeros(((H - 1) * sh + kh, (W - 1) * sw + kw, O), np.float32)
    for i in range(kh):
        for j in range(kw):
            full[i:i + sh * H:sh, j:j + sw * W:sw, :] += x @ w[:, i, j, :].T
    oh, ow = H * sh, W * sw
    t = max((H - 1) * sh + kh - oh, 0); l = max((W - 1) * sw + kw - ow, 0)
    top, left = t // 2, l // 2
    return full[top:top + oh, left:left + ow] + b


def maxpool2(x):
    H, W, C = x.shape
    v = x.reshape(H // 2, 2, W // 2, 2, C)
    return v.max(axis=(1, 3))


def unpool2(pooled, ref):
    # place each pooled value where the max was in `ref` (the pre-pool tensor)
    up = np.repeat(np.repeat(pooled, 2, 0), 2, 1)
    mx = np.repeat(np.repeat(maxpool2(ref), 2, 0), 2, 1)
    return np.where(ref == mx, up, 0).astype(np.float32)


def act(x, a):
    if a == tflite.ActivationFunctionType.RELU:
        return np.maximum(x, 0)
    if a == tflite.ActivationFunctionType.RELU6:
        return np.clip(x, 0, 6)
    assert a == 0, a
    return x


def run_numpy(layers, inp_id, out_id, x):
    T = {inp_id: x}
    pool_src = {}  # argmax tensor id -> pre-pool tensor id
    for L in layers:
        k = L['kind']; ins = L['ins']; c = L['consts']
        if k == 'CONV_2D':
            y = act(conv(T[ins[0]], c[1], c[2], L['stride'], L['pad'], dil=L['dil']), L['act'])
        elif k == 'DEPTHWISE_CONV_2D':
            assert L['mult'] == 1
            y = act(conv(T[ins[0]], c[1], c[2], L['stride'], L['pad'], depthwise=True, dil=L['dil']), L['act'])
        elif k == 'PRELU':
            a = c[1].reshape(-1)
            xx = T[ins[0]]; y = np.where(xx >= 0, xx, xx * a)
        elif k == 'ADD':
            y = act(T[ins[0]] + T[ins[1]], L['act'])
        elif k == 'CONCATENATION':
            assert L['axis'] in (3, -1)
            y = np.concatenate([T[i] for i in ins], axis=-1)
        elif k == 'MaxPoolingWithArgmax2D':
            assert L['stride'] == (2, 2) and L['filt'] == (2, 2)
            y = maxpool2(T[ins[0]]); T[L['outs'][1]] = None; pool_src[L['outs'][1]] = ins[0]
        elif k == 'MaxUnpooling2D':
            y = unpool2(T[ins[0]], T[pool_src[ins[1]]])
        elif k == 'Convolution2DTransposeBias':
            assert L['pad'] == 1  # TfLitePadding: 1 = SAME (custom op enum)
            y = conv_transpose_same(T[ins[0]], c[1], c[2], L['stride'])
        else:
            raise ValueError(k)
        T[L['outs'][0]] = y.astype(np.float32)
    return T[out_id]
