"""Produce isolated Swift Playground projects from the same SwiftUI sources."""
from pathlib import Path
import re
from zipfile import ZipFile, ZIP_DEFLATED

source = Path("Wing.swiftpm")
output = Path("Livrables")
output.mkdir(exist_ok=True)
manifest = (source / "Package.swift").read_text(encoding="utf-8")
files = {p.name: p.read_text(encoding="utf-8") for p in sorted(source.glob("*.swift"))
         if p.name != "Package.swift"}


def write(name, folder, contents):
    path = output / name
    with ZipFile(path, "w", compression=ZIP_DEFLATED) as z:
        for asset in (source / "Assets.xcassets").rglob("*"):
            if asset.suffix in (".png", ".json"):
                z.write(asset, f"{folder}.swiftpm/{asset.relative_to(source).as_posix()}")
        for filename, code in contents.items():
            z.writestr(f"{folder}.swiftpm/{filename}", code)
    with ZipFile(path) as z:
        assert z.testzip() is None
        assert sum(z.read(n).count(b"@main") for n in z.namelist() if n.endswith(".swift")) == 1
    print(path)


# Only the small launcher belongs to the interactive target. The remaining
# files build together as a local SwiftPM library with no remote dependencies.
entry = """import SwiftUI
import WingKit

@main
struct WingApp: App {
    var body: some Scene {
        WindowGroup { WingRoot() }
    }
}
"""
root = """import SwiftUI

public struct WingRoot: View {
    public init() {}
    public var body: some View {
        Surface().preferredColorScheme(.dark)
    }
}
"""
target = '.executableTarget(name: "AppModule", path: ".", resources: [.process("Assets.xcassets")])'
replacement = """.executableTarget(name: "AppModule", dependencies: ["WingKit"], path: ".", exclude: ["WingKit"], resources: [.process("Assets.xcassets")]),
              .target(name: "WingKit", path: "WingKit")"""
assert manifest.count(target) == 1
package = manifest.replace(target, replacement)
kit = {"WingKit/" + name: code for name, code in files.items()}
wing = kit["WingKit/Wing.swift"]
start = wing.index("@main")
end = wing.index("\n}", start) + 2
kit["WingKit/Wing.swift"] = wing[:start] + wing[end:]
write("Wing-iPad.zip", "Wing-052", {"Package.swift": package, "WingApp.swift": entry,
                                 "WingKit/WingRoot.swift": root, **kit})

# Alternative for Playground versions that only import a single target.
# Avoid top-level private declarations in the dynamically compiled file.
imports = "import SwiftUI\nimport Foundation\nimport Network\n"
combined = imports
for name, text in files.items():
    text = re.sub(r"^import [^\n]+\n", "", text, flags=re.M)
    text = re.sub(r"^private ", "", text, flags=re.M)
    combined += "\n// MARK: " + name + "\n" + text.strip() + "\n"
write("Wing-Compact.zip", "Wing-052-Compact", {"Package.swift": manifest, "WingApp.swift": combined})
