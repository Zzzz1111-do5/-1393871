"""Build a five-module patch, a solo flight viewer and the packaged game from this checkout.
Run python3 tools/air/build.py from the repository. The original root builds are left intact.
"""
from pathlib import Path
import subprocess
import sys
import tempfile
from xml.etree import ElementTree as ET
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "src"
CLIENT = SRC / "StarterPlayer/StarterPlayerScripts/Client"
RS = SRC / "ReplicatedStorage"
OUT = ROOT / "releases/FleetMotion"
OUT.mkdir(parents=True, exist_ok=True)
PATCH = ["AirMotion", "Afterburner", "AirModels", "AirFx", "Fly"]
SHARED = ("AirDefs CarrierMeta Config DayClock FlightModel ImportedAir ImportedTint "
          "ImportTurn Theme WeaponModels").split()
BUILD = "FleetMotion-44"

def save(path, body):
    xml = '<roblox version="4">\n' + body + '\n</roblox>\n'
    doc = ET.fromstring(xml)
    refs = [node.attrib["referent"] for node in doc.iter("Item")]
    assert len(refs) == len(set(refs))
    for node in doc.iter("ProtectedString"):
        assert node.text and node.attrib["name"] == "Source"
    path.write_bytes(xml.encode())
    print(path.name, len(refs), "instances")
    return doc

def item(kind, name, children="", source=None, properties=""):
    global serial
    serial += 1
    props = '<string name="Name">' + name + '</string>' + properties
    if source is not None:
        cdata = source.read_text(encoding="utf-8").replace("]]>", "]]]]><![CDATA[>")
        props += '<ProtectedString name="Source"><![CDATA[' + cdata + ']]></ProtectedString>'
    return f'<Item class="{kind}" referent="RBX{serial}"><Properties>{props}</Properties>\n{children}</Item>\n'

def scripts(folder, names):
    return "".join(item("ModuleScript", name, source=folder / (name + ".lua")) for name in names)

serial = 0
patch = save(OUT / 'AircraftUpdate.rbxmx', item("Folder", "AircraftUpdate", scripts(CLIENT, PATCH)))
assert len(list(patch.iter("ProtectedString"))) == len(PATCH)
for node in patch.findall("./Item/Item"):
    key = node.find("Properties/string").text
    assert node.find("Properties/ProtectedString").text == (CLIENT / (key + ".lua")).read_text(encoding='utf-8')

# The starter scene is script-free. Edit mode shows an actual Roblox parts and beams
# still from the J-20 flight. Play mode replaces that still with the animated aircraft.
still = ET.parse(Path(__file__).with_name("OpeningShot.rbxlx")).getroot()
assert [i.attrib["class"] for i in still] == ["Workspace", "Lighting"]
assert not list(still.iter("ProtectedString"))
assert len(still.findall('.//Item[@class="Beam"]')) == 68
review = item("LocalScript", "Review", scripts(CLIENT, PATCH[:-1] + ["Tint"]), Path(__file__).with_name("Preview.client.lua"))
scene = ("".join(ET.tostring(node, encoding="unicode", short_empty_elements=False) for node in still)
         + item("ReplicatedStorage", "ReplicatedStorage", scripts(RS, SHARED))
         + item("StarterPlayer", "StarterPlayer", item("StarterPlayerScripts", "StarterPlayerScripts", review)))
viewer = save(OUT / 'FlightReview.rbxlx', scene)
ids = {i.attrib["referent"] for i in viewer.iter("Item")}
assert all(ref.text in ids for ref in viewer.iter("Ref"))

# Build in a temporary folder to avoid overwriting root place files or another user's update.
with tempfile.TemporaryDirectory() as temp:
    place = Path(temp) / "RobloxTotalBattlefield.rbxlx"
    subprocess.run([sys.executable, str(ROOT / "tools/build_rbxlx.py"), str(place)], check=True)
    data = place.read_bytes()
    assert data.count(b'Config.Build = "dev"') == 1
    data = data.replace(b'Config.Build = "dev"', f'Config.Build = "{BUILD}"'.encode())
    doc = ET.fromstring(data)
    sources = [s.text for s in doc.iter("ProtectedString")]
    missing = [s for s in patch.iter("ProtectedString") if sources.count(s.text) != 1]
    assert not missing and len(sources) == len(list(SRC.rglob("*.lua")))
    output = OUT / "RobloxTotalBattlefield.zip"
    with ZipFile(output, "w", ZIP_DEFLATED, compresslevel=9) as z:
        z.writestr(place.name, data)
    with ZipFile(output) as z:
        assert z.testzip() is None and z.read(place.name) == data
    print(output.name, len(sources), 'scripts')
