# statemodify notebook on the JupyterHub 6.1.1 base image

Base image (new): Python 3.13.18, numpy 2.5.4, pandas 3.1, pyarrow 26, setuptools 84, gfortran 15.2, Ubuntu 26.04.

## What changed in `Dockerfile`

- `ARG BASE_TAG=latest` before `FROM`, used by both stages (same pattern as rgcam; the shared build workflow passes `dev` for dev builds).
- **`setuptools<82`**: statemodify does `import pkg_resources` (`hmm.py`, `res.py`, `sampler.py`, `utils.py`, `xbm_iwr.py`), which setuptools removed in version 82 (base has 84), so `import statemodify` failed
  with `ModuleNotFoundError`. The build now fails if the import fails.
- **`pyarrow<25`**: statemodify requires `numpy<2`, so pip downgrades numpy 2.5.4 to 1.26.4, but the base's pyarrow 26 needs numpy 2 (`ImportError: pyarrow requires NumPy 2.0 or newer`).
  That broke every `to_parquet()` call (`stm.xdd.convert_xdd`, used in N1 to N5). pyarrow 24 works with numpy 1.26 and pandas 3.0.6 (21 to 24 were tried). The build writes a parquet file as a check.
- **`-std=legacy` added to the StateMod Fortran compile flags** (both basins, via the `sed` that already removes `-static`): StateMod's `getdiv.for` has a `FORMAT` with a missing comma (`1x a12`). The gfortran in the
  new base (15.2) rejects it at run time (`Fortran runtime error: Missing comma between descriptors`), so StateMod stopped right after reading the diversion station file. `-std=legacy` accepts it, as the older compiler did.
  Overriding `FC` on the make command line does not work (the makefile tests `$(FC)` for `gfortran` to choose source files and fails to link `time_`), hence the `sed` on the flags.
- **Patch of statemodify's `hmm.py`**: `plot_res_quantiles` calls `plt.cm.get_cmap("BrBG")`, which matplotlib removed in 3.9 (base has 3.11), so the last Granby plot in N4 failed with `AttributeError: module 'matplotlib.cm' has no attribute 'get_cmap'`. A `sed` changes that one call to `plt.colormaps["BrBG"]`; the build fails if the line is not found. matplotlib 3.8 has no Python 3.13 wheel, so downgrading was not an option.
- **Build-time check that the executables exist** (`statemod-17.0.3-gfortran-lin-64bit-o3` for Gunnison/San Juan, `statemod` for Upper Colorado). The Fortran steps end with `; exit 0`, so a failed compile used to go unnoticed.

## Open issues

- [ ] **IMPORTANT — fragile patch on unpinned repo:  `sed` + `grep -q` patch in `Dockerfile` for `statemodify/hmm.py` (matplotlib 3.9+).** Replaces `plt.cm.get_cmap("BrBG")` with `plt.colormaps["BrBG"]`. Because `statemodify` is cloned unpinned from `main`, this patch will break the build if upstream changes that line. Authors should fix this in `IMMM-SFA/statemodify` and remove the patch from `Dockerfile`.
- [ ] `statemodify` is cloned from `main` (and the two StateMod repos from their default branches), unpinned, so builds change when those do.
- [ ] `numpy<2` (statemodify) forces numpy 1.26.4, pandas 3.0.6, scipy 1.17.1 and leaves `tifffile` (needs numpy 2.1) broken (`pip check`); the notebooks do not use it. The `pyarrow<25` pin is another consequence. Can statemodify support numpy 2.
- [ ] **Standalone pins/flags (`setuptools<82`, `-std=legacy`):** tell the statemodify authors about `pkg_resources` (setuptools 82+) and the StateMod authors about the missing comma in `getdiv.for`, so `setuptools<82` and `-std=legacy` can go.
- [ ] `-std=legacy` and `setuptools<82` apply to the whole image; other warnings from `-std=legacy` compiles were not reviewed.
