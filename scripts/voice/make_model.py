"""Adds two controls to Kokoro's own model file: extra time after any sound, and pitch (level and highest). Also reports how long each sound lasts."""
import onnx
from onnx import helper, TensorProto
m = onnx.load('../kokoro-v1.0.onnx'); g = m.graph
def rewire(old, new, skip):
    for n in g.node:
        if n.name in skip: continue
        for i, x in enumerate(n.input):
            if x == old: n.input[i] = new
def after(name, nodes):
    i = next(i for i, n in enumerate(g.node) if name in n.output)
    for k, n in enumerate(nodes): g.node.insert(i + 1 + k, n)
rewire('/encoder/Clip_output_0', 'jonas_durations', set())
after('/encoder/Clip_output_0', [helper.make_node('Add', ['/encoder/Clip_output_0', 'extra'], ['jonas_dur_sum'], name='jonas_add'),
      helper.make_node('Clip', ['jonas_dur_sum', '/encoder/bert/Constant_20_output_0'], ['jonas_durations'], name='jonas_clip')])
rewire('/encoder/Squeeze_output_0', 'jonas_pitch', set())
K = lambda name, v: g.initializer.append(helper.make_tensor(name, TensorProto.FLOAT, [1], [v]))
K('jonas_half', .5); N = lambda op, i, o: helper.make_node(op, i, [o], name=o + '_node')
# Pitch: the whole voice up or down, then jumps above `ceiling` are cut in half.
after('/encoder/Squeeze_output_0', [N('Mul', ['/encoder/Squeeze_output_0', 'pitch'], 'jonas_f'), N('Sub', ['jonas_f', 'ceiling'], 'jonas_i'), N('Mul', ['jonas_i', 'jonas_half'], 'jonas_j'),
    N('Add', ['jonas_j', 'ceiling'], 'jonas_k'), N('Greater', ['jonas_f', 'ceiling'], 'jonas_l'), N('Where', ['jonas_l', 'jonas_k', 'jonas_f'], 'jonas_pitch')])
g.input.extend([helper.make_tensor_value_info('extra', TensorProto.FLOAT, [1, None]), *[helper.make_tensor_value_info(k, TensorProto.FLOAT, [1]) for k in ('pitch', 'ceiling')]])
g.output.append(helper.make_tensor_value_info('jonas_durations', TensorProto.FLOAT, [1, None]))
onnx.save(m, '../kokoro-jonas.onnx'); print('ok')
