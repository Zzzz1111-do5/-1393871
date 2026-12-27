"""取回《赤桥雪谷》地图。优先使用本地分卷，可从本项目的公开 GitHub 仓库补齐缺少的分卷。"""
import argparse
import hashlib
from pathlib import Path
import shutil
import sys
import tempfile
import urllib.error
import urllib.request
import zipfile

HERE = Path(__file__).resolve().parent
REMOTE = ("https://raw.githubusercontent.com/Zzzz1111-do5/-1393871/"
          "refs/heads/claude/keen-heisenberg-6zzaoc/maps/VermilionPass/")
READY_REMOTE = "https://raw.githubusercontent.com/Zzzz1111-do5/-1393871/693d49095f113c3107fe5303356d2d6006b1a3ac/maps/VermilionPass/"

# 分卷前缀、分卷数、还原文件名、字节数、SHA-256
FILES = {
    "ready": ("Roblox/VermilionPass_Ready.rbxl.zip", 12, "VermilionPass_Ready.rbxl", 82366352,
              "b2a0c663f197f401d7467c0a136914f01d724fccccedc369e108c2e024841c83"),
    "place": ("Roblox/VermilionPass.rbxlx.zip", 4, "VermilionPass.rbxlx", 92452708,
              "ac47de1c23fce1dc80185b07148db238f0e09d573c2b330c28c98453f5184d84"),
    "model": ("Roblox/VermilionPass.rbxmx.zip", 2, "VermilionPass.rbxmx", 56899101,
              "ff238585f095e4a225b885666e224509a6da253ec970036211daf6c8a5950fed"),
    "blender": ("Blender/VermilionPass_Studio.zip", 23, "VermilionPass_Studio.blend", 168587849,
                "7c1646d07422583abd24d5f46d7ff7fc526bee714da87c0c2a99cfda2d558983"),
}
PARTS = {
    "Roblox/VermilionPass_Ready.rbxl.zip.001": "67c0c0bcafb9017df895e87f81e5afdbc00c548d915aff66277ba9c05cec5b14",
    "Roblox/VermilionPass_Ready.rbxl.zip.002": "170d52d18034f78ca34be35c865fa1e7223b75031aa45e6860a6de9d9858ff28",
    "Roblox/VermilionPass_Ready.rbxl.zip.003": "3b50876ddc589b4e92a0cc77e988c6348d79382c527f5e49458835722a3c01dd",
    "Roblox/VermilionPass_Ready.rbxl.zip.004": "b57a74ce7f81d43ddae5d2344f6106c173e13b83340ce0bc78ce81cb76350b5b",
    "Roblox/VermilionPass_Ready.rbxl.zip.005": "3232639de43849dcea710f50590e330ad247932ab0a0e32f25c8f43b3009b509",
    "Roblox/VermilionPass_Ready.rbxl.zip.006": "1b041614c66669848b6743b5a6eb38d2c41f07e63319c93abbb0b22e057358e9",
    "Roblox/VermilionPass_Ready.rbxl.zip.007": "85117d29fc3ba371cb096d40fac98e3b4113f86244c45b6e6df3bfbab285b416",
    "Roblox/VermilionPass_Ready.rbxl.zip.008": "cb1e7ea8b73b5838ffdd2bdbac01801e20f3e1d779e26e6b38eaa6d32e576089",
    "Roblox/VermilionPass_Ready.rbxl.zip.009": "cba969431584a942fa44d116faa6e82de23b95ffa333295af94dc43e4df4f7ff",
    "Roblox/VermilionPass_Ready.rbxl.zip.010": "edbeb636eca66612376b277e210046ada0d236af7bdec58c132269928da20550",
    "Roblox/VermilionPass_Ready.rbxl.zip.011": "a2deb22ffe2df83c2b38ee86ad5d2559a40ba587e98a224092d231298415b861",
    "Roblox/VermilionPass_Ready.rbxl.zip.012": "0a2233a054194afc3151337b414e184cd4e6baf1324816fca9953b99922e3302",
    "Blender/VermilionPass_Studio.zip.001": "ef716826afe23e52bfcbbc9fee7129e217df1e27e725a6fe25fcf67a68f3530b",
    "Blender/VermilionPass_Studio.zip.002": "4e6db9ceefb5156ae3fae67f77559a68f05dde6b17d0dafff3e267469ff300dd",
    "Blender/VermilionPass_Studio.zip.003": "5f039597b5d836f2e9125b66f446329cfe1d0cb50ddbd346567d348dcebd1167",
    "Blender/VermilionPass_Studio.zip.004": "990d5839ecf80641fddeed4676c086dfc38bce6985c89a284584f3a339d55067",
    "Blender/VermilionPass_Studio.zip.005": "78f3631a286321af9aa2523ac268893057394aa2815f491a0666c5774e1834f2",
    "Blender/VermilionPass_Studio.zip.006": "05f49a8cb949bbee186ac45c60de4c3add2c57e60a33975696e72d3fc3a9ec1e",
    "Blender/VermilionPass_Studio.zip.007": "db1033c2b25a22f1999eb434ed1901b33fb33ac6d29bc04cf5c320bd41d96dde",
    "Blender/VermilionPass_Studio.zip.008": "0fc666bf19489ad894dddb42ba5165c26f0ea0bde492be0486fe04f01e6bd87d",
    "Blender/VermilionPass_Studio.zip.009": "fa4068ca78d47bf08014628c9eb7547721a44e21af85d85d670c9b180e50e194",
    "Blender/VermilionPass_Studio.zip.010": "d9c272f3dc369466828469725f106b44304ddedc94446f13da5885e8de001d20",
    "Blender/VermilionPass_Studio.zip.011": "3df46e57fae749a0228493e40675015f2702fd5b7e66a78355af4e62e37240d2",
    "Blender/VermilionPass_Studio.zip.012": "441d64da1febafcb92dcf8cff707452759b8e5e0d206fefa15375171770a8765",
    "Blender/VermilionPass_Studio.zip.013": "f38ab6f77558ee90878dbafaa67cbe3dfab400eb847c245ea2988d5d5cb26f4d",
    "Blender/VermilionPass_Studio.zip.014": "6abc52764dcce07430b4862352b1122daec227307694f07da4f4127520c81aea",
    "Blender/VermilionPass_Studio.zip.015": "47547314b615c6b8c4d032bad244f4b756253534d26fc196df8c8d4cbd4243c6",
    "Blender/VermilionPass_Studio.zip.016": "c1296477dc93671238965ce37c96fac98d4d8ae431fec78e4bc5a19580532513",
    "Blender/VermilionPass_Studio.zip.017": "5d9d752df0bbb0414b4a57d8e0df1339d1b4ddbec14a782c0321961b2a1d7772",
    "Blender/VermilionPass_Studio.zip.018": "c91a357082be7909f3047b12add35ac5bd771042c79ed2dd0eb1dbf9d9738043",
    "Blender/VermilionPass_Studio.zip.019": "c5103b5af6a6c16b7209b95eeb9c56919b698b9180aff62cc755269ed692153f",
    "Blender/VermilionPass_Studio.zip.020": "c20850286d0f9d4aa9698c9e4579679a04716881f7d32b0be089dc49ca01ea58",
    "Blender/VermilionPass_Studio.zip.021": "760f0b15597e14f97f7d730979696b1e350d566221787ced54d9e246e961e7d3",
    "Blender/VermilionPass_Studio.zip.022": "558922d6be62c9bee8fa5451b62b5aae01fe0ac14d17faf0d644a60d9d8b40ab",
    "Blender/VermilionPass_Studio.zip.023": "7b83ffb1fc2cb4235e6c2a3458ecc708091c48e8cc9ab80a9ade8fdcf8477069",
    "Roblox/VermilionPass.rbxlx.zip.001": "e2fca8fbe44418fd651a5af209ac7b7684fd443dff2cbded254c813282f569bd",
    "Roblox/VermilionPass.rbxlx.zip.002": "af98abfd809f2bfb7f60c0eadcdbcfa26b24d4d46e34e96fe769efd455347236",
    "Roblox/VermilionPass.rbxlx.zip.003": "5cd7c80a592d75c224620283d1d142d0c9bbcce198ce08c95d0fd5031e493c26",
    "Roblox/VermilionPass.rbxlx.zip.004": "88c1342cf7411fc1dbe3fda79990f3d7204422b6b2490013be36f45249cd41d6",
    "Roblox/VermilionPass.rbxmx.zip.001": "c905a4ac54f1aeaaf959d7c9c5921f93cad5d2cdd9c8de93a494e9ee2fbde820",
    "Roblox/VermilionPass.rbxmx.zip.002": "ce80078a4133f1ca064e63892ad0438750b08743f8141f0506b90208271a6b02",
}

def sha(path):
    checksum = hashlib.sha256()
    with path.open("rb") as f:
        for part in iter(lambda: f.read(1024 * 1024), b""):
            checksum.update(part)
    return checksum.hexdigest()


def restore(key, output, offline):
    prefix, count, name, size, expected = FILES[key]
    target = output / name
    if target.exists() or target.is_symlink():
        if target.is_file() and sha(target) == expected:
            print("已有完整文件", target)
            return
        raise FileExistsError(f"保留已有文件 {target}。请使用 --out 指定其他文件夹。")
    with tempfile.TemporaryDirectory(dir=output) as work:
        joined = Path(work) / "combined.zip"
        with joined.open("wb") as stream:
            for number in range(1, count + 1):
                path = f"{prefix}.{number:03d}"
                local = HERE / path
                if local.is_file():
                    print("读取本地分卷", path, flush=True)
                    data = local.read_bytes()
                else:
                    if offline:
                        raise FileNotFoundError(f"离线模式缺少 {path}")
                    print("从 GitHub 下载", path, flush=True)
                    remote = READY_REMOTE if key == "ready" else REMOTE
                    with urllib.request.urlopen(remote + path, timeout=100) as f:
                        data = f.read(7 * 1024 * 1024 + 1)
                if hashlib.sha256(data).hexdigest() != PARTS[path]:
                    raise ValueError(f"分卷校验失败，请检查 {path}")
                stream.write(data)
        raw = Path(work) / name
        with zipfile.ZipFile(joined) as archive:
            if archive.namelist() != [name] or archive.getinfo(name).file_size != size:
                raise ValueError("压缩包中的文件名或大小有误")
            with archive.open(name) as src, raw.open("xb") as dst:
                shutil.copyfileobj(src, dst)
        if raw.stat().st_size != size or sha(raw) != expected:
            raise ValueError("文件校验失败 " + name)
        with raw.open("rb") as src, target.open("xb") as dst:
            shutil.copyfileobj(src, dst)
        print("校验完成", target)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("type", nargs="?", choices=[*FILES, "all"], default="place",
                   help="ready 为单文件新版，place 为原版场景，model 为模型，blender 为源文件，all 为全部")
    p.add_argument("--offline", action="store_true", help="仅读取本地分卷")
    p.add_argument("--out", type=Path, default=HERE / "Recovered", help="文件输出目录")
    args = p.parse_args()
    args.out.mkdir(exist_ok=True, parents=True)
    for key in FILES if args.type == "all" else [args.type]:
        restore(key, args.out, args.offline)

if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, zipfile.BadZipFile, urllib.error.URLError) as exc:
        print("未能还原。", exc, file=sys.stderr)
        sys.exit(1)
