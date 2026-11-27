"""Pack Redbird's 46 factory AIFF files as one little-endian PCM bank."""
import pathlib
import struct
import sys


def read_pcm(source):
    data = source.read_bytes()
    if data[:4] != b"FORM" or data[8:12] != b"AIFF":
        raise ValueError(f"{source}: expected a classic AIFF")
    chunks = {}
    offset = 12
    while offset + 8 <= len(data):
        tag, size = struct.unpack_from(">4sI", data, offset)
        end = offset + 8 + size
        if end > len(data):
            raise ValueError(f"{source}: truncated AIFF chunk")
        chunks[tag] = data[offset + 8:end]
        offset = end + (size & 1)
    channels, count, bits = struct.unpack_from(">HIH", chunks[b"COMM"])
    if (channels, bits, chunks[b"COMM"][8:18]) != (1, 16, bytes.fromhex("400eac44000000000000")):
        raise ValueError(f"{source}: expected mono 16-bit PCM at 44,100 Hz")
    sound = chunks[b"SSND"]
    skip = struct.unpack_from(">I", sound)[0]
    start = 8 + skip
    pcm = struct.unpack_from(f">{count}h", sound, start)
    return struct.pack(f"<{count}h", *pcm)


root, output = map(pathlib.Path, sys.argv[1:])
samples = [read_pcm(root / str(resource_id)) for resource_id in range(1000, 1046)]
with output.open("wb") as bank:
    bank.write(b"RBD1")
    bank.write(struct.pack("<46I", *(len(sample) // 2 for sample in samples)))
    bank.writelines(samples)
