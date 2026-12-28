# How the secretaries are made

One portrait picture becomes a talking 3D head of about half a million triangles that a phone can draw.

1. `src/run.sh portrait.png raw.glb 1536 1` turns the picture into a mesh with [TRELLIS.2](https://github.com/microsoft/TRELLIS.2)
   (the MLX port, on an Apple silicon Mac). Put the result in `build/<name>/raw.glb`.
2. `src/one.sh <name>` lines the mesh up with the picture, finds eyes and mouth, and adds eyeballs, lids, teeth and a tongue.
   It needs Python with numpy, scipy, opencv, trimesh, torch and mtldiffrast. Face landmarks come from macOS
   (`swiftc -O src/marks2.swift -o src/marks2`).
3. `src/pack.py <name>` writes `out/<name>.head`, which goes into `shared/secretaries/`. `src/flat.py` makes the three flat pictures.

`voice/` holds the few hundred numbers that turn the sound being played into mouth shapes, and the script that trained them.

The faces are drawn by an image model and belong to nobody real. Please keep it that way in pull requests.
