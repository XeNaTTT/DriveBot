"""Bake tileable height derivatives, pore occlusion, roughness and mist noise."""
from pathlib import Path
import numpy as np
from PIL import Image

out = Path(__file__).resolve().parents[1] / "godot/data"
rng = np.random.default_rng(1976)
size = 512
freq = np.fft.fftfreq(size)
radius = np.hypot(freq[None, :], freq[:, None])


def band(scale):
    field = np.fft.fft2(rng.normal(size=radius.shape))
    values = np.fft.ifft2(field * np.exp(-((radius * scale) ** 2))).real
    return values / values.std()


def save(name, *channels):
    data = np.clip(np.stack(channels, axis=-1), 0, 1)
    Image.fromarray(np.rint(data * 255).astype("uint8")).save(out / (name + ".png"))


mist = band(58) * .15 + band(18) * .065 + band(6) * .025 + .5
grain = band(2)
height = grain * .26 + band(5) * .15 + mist
dx, dy = [np.roll(height, -1, i) - np.roll(height, 1, i) for i in (1, 0)]
length = np.sqrt(1 + dx ** 2 + dy ** 2)
save("miami_normal", .5 - .5 * dx / length, .5 + .5 * dy / length, .5 + .5 / length)
cavity = sum(np.maximum(0, np.roll(height, d, i) - height)
             for i in (0, 1) for d in (-4, -1, 1, 4)) / 8
save("miami_surface", 1 - .85 * cavity, .24 + .68 * mist + .065 * grain, mist)
