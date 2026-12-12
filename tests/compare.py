"""Compare the Rust and Zig implementations via the published C ABI on the same host."""

import argparse
import collections
import ctypes as c
import json
import math
import random
import sys
import tempfile
from pathlib import Path

#-----------------------------------------------------------------------------------------------------------------------
Ptr = c.c_void_p
Out = c.POINTER(Ptr)
U32 = c.c_uint32
Size = c.c_size_t
Library = c.WinDLL if sys.platform == "win32" else c.CDLL
Function = c.WINFUNCTYPE if sys.platform == "win32" else c.CFUNCTYPE

#=======================================================================================================================
# C ABI
#=======================================================================================================================
class Slice(c.Structure):
    _fields_ = [("ptr", c.c_char_p), ("len", Size)]

    @classmethod
    def of(cls, data):
        if isinstance(data, (str, Path)):
            data = str(data).encode()
        return cls(data, len(data))

#-----------------------------------------------------------------------------------------------------------------------
def call(obj, slot, result, types=(), args=()):
    ptr = c.cast(obj, c.POINTER(c.POINTER(Ptr)))[0][slot]
    return Function(result, Ptr, *types)(ptr)(obj, *args)

#-----------------------------------------------------------------------------------------------------------------------
def release(obj):
    assert call(obj, 2, U32) == 0

#-----------------------------------------------------------------------------------------------------------------------
def export(obj, slot):
    handle, buf, length = Ptr(), Ptr(), Size()
    assert call(obj, slot, U32, (Out,), (c.byref(handle),)) == 0
    try:
        params = (c.byref(buf), c.byref(length))
        assert call(handle, 5, U32, (Out, c.POINTER(Size)), params) == 0
        assert call(handle, 3, Size) == length.value
        assert call(handle, 4, Ptr) == buf.value
        return c.string_at(buf, length.value)
    finally:
        release(handle)

#-----------------------------------------------------------------------------------------------------------------------
class SDK:
    def __init__(self, path):
        self.lib = Library(str(path.resolve(strict=True)))

    def run(self, version, kind, raw, folder=None):
        prefix = "lp_project_" if version == 1 else "lp_proofread_project_"
        name = {
            "new": "create",
            "json": "load_json",
            "txt": "import_lp_text",
            "json_path": "load_json_file",
            "txt_path": "import_lp_file",
        }[kind]
        load = getattr(self.lib, prefix + name)
        load.restype = U32
        obj = Ptr()
        if kind == "new":
            load.argtypes = [Out]
            hr = load(c.byref(obj))
        else:
            load.argtypes = [Slice, Out]
            hr = load(raw if isinstance(raw, Slice) else Slice.of(raw), c.byref(obj))
        if hr:
            assert not obj.value
            return hr, None, None
        try:
            first = 20 if version == 1 else 16
            txt, doc = export(obj, first), export(obj, first + 2)
            assert json.loads(doc)["schema_version"] == version
            txt.decode()
            if folder:
                for slot, expected, ext in [(first + 1, txt, "txt"), (first + 3, doc, "json")]:
                    file = folder / ("输出🐧 空格." + ext)
                    assert call(obj, slot, U32, (Slice,), (Slice.of(file),)) == 0
                    assert file.read_bytes() == expected
                    assert call(obj, slot, U32, (Slice,), (Slice(None, 0),)) == 0x80070057
                    assert call(obj, slot, U32, (Slice,), (Slice.of(folder),)) == 0x80041002
            return 0, txt, doc
        finally:
            release(obj)

#=======================================================================================================================
# Document corpus
#=======================================================================================================================
def dumps(obj):
    return json.dumps(obj, ensure_ascii=False, allow_nan=False).encode()

#-----------------------------------------------------------------------------------------------------------------------
def label(x=0.25, y=0.5, text="🐧"):
    return dict(x=x, y=y, category_index=1, text=text)

#-----------------------------------------------------------------------------------------------------------------------
def samples(version, wide):
    yield "default", "new", None
    for name, raw in {
        "empty": "1,0\n-\n-",
        "mixed": "\ufeff　+1 , 3\r\n- \r　 A\tB  \r\n框内\t\r-\n\n备注\r\n\n>>>>>>>>[目录🐧.png]<<<<<<<<\r"
                 "ignored\n----------------[+2]----------------[ +.43,2.5e-1,2,ignored]\r\n行一\r\n\r\n行二\r"
                 "----------------[99]----------------[-0,0.99995]\r\n\n>>>>>>>>[]<<<<<<<<\n",
        "control": "1,0\n-\n-\n\a\b\f\n\t\x00\x0b\x1f\u007f/\u2028\u2029\ufeff\n>>>>>>>>[🐧]<<<<<<<<",
        "comments": "1,0\n-\n-\n----------------[1]----------------[3,2]\ncomment\n\n",
        "invalid body": "1,0\n-\n-\n>>>>>>>>[file]<<<<<<<<\n----------------[1]----------------[0,0]\na\n"
                        "----------------[0]----------------[NaN,1]\n----------------[2]----------------[1_0,0]\n"
                        "----------------[1]----------------[0x1.0p1,0]\n----------------[3]----------------[0,1,]\n",
        "uint32": "4294967295,4294967295\n-\n-\n>>>>>>>>[p]<<<<<<<<\n"
                  "----------------[4294967295]----------------[0,1,4294967295]\ntext",
    }.items():
        yield name, "txt", raw

    coords = [-0.0, 0.03125, -0.09375, 0.00005, 0.00015, 0.99995, 0.49995, -1.23445, 1.23455, 0.3886, 0.1367,
              1e-5, 1e-6, 1e15, 1e16, 1e23, 5e-324, sys.float_info.max]
    if wide:
        rng = random.Random(19260817)
        coords.extend(rng.uniform(-3, 3) for _ in range(256))
        for n in range(0, 10000, 59):
            midpoint = (n + 0.5) / 10000
            coords.extend([math.nextafter(midpoint, 0), midpoint, math.nextafter(midpoint, 1)])
    data = "1,0\n-\n框内\n框外\n-\n>>>>>>>>[float]<<<<<<<<\n"
    data += "".join(f"----------------[{i}]----------------[{x!r},{-x!r},0]\n{i}\n" for i, x in enumerate(coords))
    yield "rounding", "txt", data

    base = dict(schema_version=version, lp_version=[3, 5], categories=["A", "框 外", "", "A"], comment="👀\r行\n")
    yield "BOM", "json", b"\xef\xbb\xbf" + dumps(base)
    yield "unknown", "json", dumps(dict(base, extra={"meaning": [None, 4]}, pages=[dict(name="空页")]))
    yield "nested", "json", dumps(dict(base, pages=[dict(name=f"{i}.png") for i in range(48)]))
    if version == 1:
        labels = [dict(x=0, y=-0.0, category_index=0),
                  dict(x=0.5, y=-1.0, category_index=4294967295, translation="原\x00文", proofread_text="未确认"),
                  dict(x=1.23445, y=0.00015, category_index=2, translation="aaa", proofread_text="定稿\r\n\r行\r",
                       proofread_confirmed=True)]
        yield "no schema", "json", "{}"
        yield "legacy", "json", dumps(dict(base, pages=[dict(name="abc.jpg", labels=labels)]))
    else:
        translations = [label(text="译文一"), label(text="译文二"), label(text="译文三")]
        proofs = [dict(label(text="第三条"), origin_translation_index=2, proofread_confirmed=True),
                  dict(label(text="删除"), origin_translation_index=1, deleted=True),
                  dict(label(text="新增"), origin_translation_index=None),
                  dict(label(text="第一条"), origin_translation_index=0)]
        for enabled in [False, True]:
            for state in [False, True]:
                for has_labels in [False, True]:
                    page = dict(name="proof", translation_labels=translations, proofread_initialized=state)
                    if has_labels:
                        page["proofread_labels"] = proofs
                    doc = dict(base, proofread_mode=enabled, pages=[page])
                    yield f"proof-{int(enabled)}{int(state)}{int(has_labels)}", "json", dumps(doc)
        for i, items in enumerate([
            [dict(label(), deleted=True)],
            [dict(label(), origin_translation_index=1)],
            [dict(label(), origin_translation_index=-1)],
            [dict(label(), origin_translation_index=0)] * 2,
            [dict(label(), origin_translation_index="0")],
            [dict(label(), origin_translation_index=0.0)],
        ]):
            page = dict(name="p", translation_labels=[label()], proofread_labels=items)
            yield f"bad origin {i}", "json", dumps(dict(base, pages=[page]))

    for i, s in enumerate(["", "x", "1", "-0,0\n-\n-", "1,2,3\n-\n-", "1,_0\n-\n-", "4294967296,2\n-\n-",
                           "1,0\n-\nnot closed", "1,0\nX\n-", b"\xff\xfe", Slice(None, 1), Slice(None, 0)]):
        yield f"invalid LP {i}", "txt", s
    for i, s in enumerate(["", "broken", "[]", "null", "{}", "true", b"\xc0\x80", Slice(None, 1), Slice(None, 0),
                           '{"schema_version":1,"schema_version":1}', '{"schema_version":2,"schema_version":2}',
                           '{"schema_version":1.0}', '{"schema_version":2.0}', '{"schema_version":"1"}',
                           '{"schema_version":"2"}', '{"schema_version":3}', '{"schema_version":-1}',
                           '{"schema_version":1}', '{"schema_version":2}', '{"schema_version":1} garbage',
                           '{"schema_version":2} garbage', '{"schema_version":1,"comment":"\\ud800"}']):
        yield f"JSON token {i}", "json", s
    for i, raw in enumerate(["[1]", "[1,[1,0],[],\"\",[[\"p\",[[0.125,-0.5,2,\"t\"]]]]]", "[2]", "[2,[1,0]]"]):
        yield f"positional {i}", "json", raw
    for i, bad in enumerate([dict(comment=[72]), dict(comment=None), dict(categories=["a", 1]), dict(pages=[{}]),
                             dict(lp_version=[1]), dict(lp_version=[1, 0, 0]), dict(lp_version=[-1, 0]),
                             dict(lp_version=["1", "2"]), dict(lp_version=[0, 4294967296]), dict(pages=None)]):
        yield f"JSON type {i}", "json", dumps(dict(base, **bad))
    for i, bad in enumerate([dict(x="0"), dict(x=None), dict(y=[]), dict(category_index=1.0),
                             dict(category_index=2**32), dict(category_index=-1), dict(category_index=True)]):
        key = "labels" if version == 1 else "translation_labels"
        page = {"name": "bad", key: [dict(label(), **bad)]}
        yield f"bad label {i}", "json", dumps(dict(base, pages=[page]))

#=======================================================================================================================
# Differential checks
#=======================================================================================================================
def context(left, right):
    offset = next((i for i, (a, b) in enumerate(zip(left, right)) if a != b), min(len(left), len(right)))
    window = slice(max(0, offset - 24), offset + 44)
    return f"byte {offset} Rust={left[window]!r} candidate={right[window]!r}"

#-----------------------------------------------------------------------------------------------------------------------
def main():
    if not __debug__:
        raise RuntimeError("Run the comparison with Python assertions enabled")
    parser = argparse.ArgumentParser()
    parser.add_argument("--wide", action="store_true", help="Add 766 deterministic arbitrary and boundary coordinates")
    parser.add_argument("rust", type=Path, help="Original Rust shared library")
    parser.add_argument("zig", type=Path, help="Candidate Zig shared library")
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args()
    rust = SDK(args.rust)
    zig = SDK(args.zig)
    assert rust.lib._handle != zig.lib._handle, "Expected two distinct libraries"
    stats = collections.Counter()
    differences = collections.Counter()

    def check(desc, version, kind, payload, folder=None):
        if args.verbose:
            print(desc, flush=True)
        left = rust.run(version, kind, payload, folder)
        right = zig.run(version, kind, payload, folder)
        stats["comparisons"] += 1

        def mismatch(tag, detail):
            differences[tag] += 1
            if args.verbose or differences[tag] <= 5:
                print(f"  {tag:<20} {desc} {detail}")

        if left[0] != right[0]:
            mismatch("HRESULT", f"Rust=0x{left[0]:08x} candidate=0x{right[0]:08x}")
        elif left[0]:
            stats["matching errors"] += 1
        else:
            stats["both loaded"] += 1
            if left[1] != right[1]:
                mismatch("TXT", context(left[1], right[1]))
            expected = left[2]
            if version == 2:
                # The original SDK predates project names. These fixtures all have the default name.
                expected = expected.replace(b'  "lp_version":', b'  "name": "",\n  "lp_version":', 1)
            if expected != right[2]:
                same = json.loads(expected) == json.loads(right[2])
                mismatch("JSON formatting" if same else "JSON values", context(expected, right[2]))
        return left, right

    with tempfile.TemporaryDirectory(prefix="sdk-文件-") as tmp:
        folder = Path(tmp)
        for version in [1, 2]:
            for name, kind, payload in samples(version, args.wide):
                desc = f"v{version} {name}"
                pair = check(desc, version, kind, payload)
                for index, ext in [(1, "txt"), (2, "json")]:
                    seen = set()
                    for writer, output in zip(["Rust", "Zig"], pair):
                        if output[0] or output[index] in seen:
                            continue
                        # Both readers consume the identical payload. Cross-version JSON must be rejected.
                        seen.add(output[index])
                        cross = f"{desc} <- {writer} {ext}"
                        results = check(cross, version, ext, output[index])
                        assert not any(row[0] for row in results), cross
                        stats["cross loads"] += 1
                        if ext == "json":
                            wrong = check(cross + " wrong schema", 3 - version, ext, output[index])
                            assert wrong[0][0] == 0x80041001
                if name in ["mixed", "BOM", "legacy", "proof-111"]:
                    path = folder / ("输入🐧 空格." + kind)
                    path.write_bytes(payload if isinstance(payload, bytes) else payload.encode())
                    same = check(desc + " disk", version, kind + "_path", path, folder)
                    assert pair == same
            for kind in ["json_path", "txt_path"]:
                for i, path in enumerate([folder / "missing", folder, b"", b"\xff", b"in\x00valid", Slice(None, 1)]):
                    check(f"v{version} {kind} invalid path {i}", version, kind, path)
                invalid = folder / "invalid UTF-8"
                invalid.write_bytes(b"\x80")
                check(f"v{version} {kind} invalid encoding", version, kind, invalid)
    print("Rust vs Zig", dict(stats))
    print("Differences", dict(differences))
    return 1 if differences else 0

#-----------------------------------------------------------------------------------------------------------------------
if __name__ == "__main__":
    sys.exit(main())
