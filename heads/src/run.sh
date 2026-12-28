#!/bin/bash
# run.sh picture.png out.glb resolution seed   (needs TRELLIS.2 and its Python; H3D is the folder they are in)
H3D=${H3D:?set H3D to the folder with TRELLIS.2 and its python}
export H3D PYTHONDONTWRITEBYTECODE=1
exec nice -n 5 "${PYTHON:-python3}" -u "$(dirname "$0")/gen.py" "$@"
