# statemodify notebook on the JupyterHub 6.1.1 base image

Date: 2026-12-01. Branch `emudhra-ca-update-v2`. Base: `msdlive-platform` `jupyter/base-jupyter-notebook`
(see `NOTES-6.1.1-upgrade.md` there and in `jupyter-notebook-rgcam`). Only `Dockerfile` changed; the notebooks, `msdlive_hooks`, the makefiles and `docker-compose.yml` are untouched.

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
- **Patch of statemodify's `hmm.py`**: `plot_res_quantiles` calls `plt.cm.get_cmap("BrBG")`, which matplotlib removed in 3.9 (base has 3.11), so the last Granby plot in N4 failed with
  `AttributeError: module 'matplotlib.cm' has no attribute 'get_cmap'`. A `sed` changes that one call to `plt.colormaps["BrBG"]`; the build fails if the line is not found. matplotlib 3.8 has no Python 3.13 wheel,
  so downgrading was not an option.
- **Build-time check that the executables exist** (`statemod-17.0.3-gfortran-lin-64bit-o3` for Gunnison/San Juan, `statemod` for Upper Colorado). The Fortran steps end with `; exit 0`, so a failed compile used to go unnoticed.

## Data path

Nothing to change: all five notebooks already read `DATA_DIR` (falling back to `~/data`), copy it to a writable run folder, and `docker-compose.yml` already sets `DATA_DIR=/home/jovyan/data`. The `msdlive_hooks` plugin only copies `/data` into `~/data`.

## eMudhra

Nothing statemodify-specific beyond the base (Python, pip, certifi and OpenSSL come from it). The image downloads from GitHub at build time only.

## Open issues

- [ ] `statemodify` is cloned from `main` (and the two StateMod repos from their default branches), unpinned, so builds change when those do.
- [ ] `numpy<2` (statemodify) forces numpy 1.26.4, pandas 3.0.6, scipy 1.17.1 and leaves `tifffile` (needs numpy 2.1) broken (`pip check`); the notebooks do not use it. The `pyarrow<25` pin is another consequence. Ask the statemodify authors to support numpy 2.
- [ ] Tell the statemodify authors about `pkg_resources` (setuptools 82+) and `plt.cm.get_cmap` (matplotlib 3.9+), and the StateMod authors about the missing comma in `getdiv.for`, so `-std=legacy`, `setuptools<82` and the `hmm.py` patch can go.
- [ ] `-std=legacy` and `setuptools<82` apply to the whole image; other warnings from `-std=legacy` compiles were not reviewed. Results were not compared with the old image.
- [ ] Not tested on AWS. Notebooks were run headless locally with the data mounted read-only at `/data` and `DATA_DIR=/data`, like AWS.
