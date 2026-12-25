# Settings loaded by dmgbuild from the project root.
files = [defines.get("app", "Contour 1.10.0.app"), "docs/First Launch Guide.txt"]
symlinks = {"Applications": "/Applications"}
icon = "Assets/Contour.icns"
background = ".build/release/background.png"
window_rect = ((180, 140), (680, 500))
icon_locations = {"Contour 1.10.0.app": (176, 196), "Applications": (504, 196),
                  "First Launch Guide.txt": (340, 365)}
icon_size = 96
text_size = 14
