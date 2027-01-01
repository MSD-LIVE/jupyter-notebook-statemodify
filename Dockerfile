# Extend the MSD-LIVE Centos 7 Jupyter Notebook container
# Use a mutli-stage build to keep the final image small
# BASE_TAG: 'latest' for main builds, 'dev' for dev builds (passed by the shared build workflow)
ARG BASE_TAG=latest
FROM ghcr.io/msd-live/jupyter/datascience-notebook:${BASE_TAG} as build-image
USER root

# make a directory to store builds in
RUN mkdir -p /usr/src/statemodify

# Remove all the .git folders so they are not included in the final image.  Some of them
# were really huge.
RUN cd /usr/src/statemodify \
    && git clone --single-branch --branch main https://github.com/IMMM-SFA/statemodify.git
RUN rm -rf /usr/src/statemodify/statemodify/.git

# for Gunnison and San Juan Dolores
RUN cd /usr/src/statemodify \
    && git clone https://github.com/OpenCDSS/cdss-app-statemod-fortran.git statemod_gunnison_sjd
RUN rm -rf /usr/src/statemodify/statemod_gunnison_sjd/.git

# for Upper Colorado
RUN cd /usr/src/statemodify \
    && git clone https://github.com/rg727/cdss-app-statemod-fortran.git statemod_upper_co
RUN rm -rf /usr/src/statemodify/statemod_upper_co/.git


FROM ghcr.io/msd-live/jupyter/datascience-notebook:${BASE_TAG} as main-image
USER root

# Add core libraries needed to run Fortran model
RUN apt -y update && apt -y install gfortran make file

COPY --from=build-image "/usr/src/statemodify" "/usr/src/statemodify"

RUN cd /usr/src/statemodify/statemodify && pip install -e .

# statemodify does `import pkg_resources` (hmm.py, res.py, sampler.py, utils.py, xbm_iwr.py), which setuptools removed in
# version 82 (the 6.1.1 base ships 84). Keep setuptools below 82 until statemodify stops using it.
# statemodify requires numpy<2 but the base ships pyarrow 26, which needs numpy 2 ("ImportError: pyarrow requires NumPy 2.0 or newer"),
# so reading/writing parquet (statemodify xdd.convert_xdd) fails. pyarrow 24 works with numpy 1.26 and pandas 3.
RUN pip install "setuptools<82" "pyarrow<25" && python -c "import statemodify, pyarrow, pandas as pd; pd.DataFrame({'a': [1]}).to_parquet('/tmp/t.parquet')"

# Before building, we have to update the makefiles because there are problems that
# prevent it from compiling (search for MSD-LIVE in the makefiles for more details)
COPY ./makefile.statemod_gunnison_sjd /usr/src/statemodify/statemod_gunnison_sjd/src/main/fortran/makefile
COPY ./makefile.statemod_upper_co /usr/src/statemodify/statemod_upper_co/src/main/fortran/makefile

# statemodify hmm.py (plot_res_quantiles) calls plt.cm.get_cmap("BrBG"), which matplotlib removed in 3.9 (the 6.1.1 base ships 3.11):
# "AttributeError: module 'matplotlib.cm' has no attribute 'get_cmap'" (N4 notebook). matplotlib 3.8 has no Python 3.13 wheel, so patch the
# one call to the supported API. The build fails if the line is not found (remove this step once statemodify is fixed upstream).
RUN sed -i 's/plt\.cm\.get_cmap("BrBG")/plt.colormaps["BrBG"]/' /usr/src/statemodify/statemodify/statemodify/hmm.py \
    && grep -q 'plt.colormaps\["BrBG"\]' /usr/src/statemodify/statemodify/statemodify/hmm.py

# -std=legacy: StateMod has a FORMAT with a missing comma (getdiv.for: "1x a12"). The gfortran in the 6.1.1 base (15.x) rejects it at
# runtime ("Fortran runtime error: Missing comma between descriptors"); -std=legacy accepts it, as the older compiler did.
# for Gunnison and San Juan Dolores
RUN cd /usr/src/statemodify/statemod_gunnison_sjd/src/main/fortran \
    && sed -i.bak -e s/-static//g -e 's/-fno-align-commons/-fno-align-commons -std=legacy/g' makefile \
    && make veryclean \
    && make statemod; exit 0

# for Upper Colorado
RUN cd /usr/src/statemodify/statemod_upper_co/src/main/fortran \
    && sed -i.bak -e s/-static//g -e 's/-fno-align-commons/-fno-align-commons -std=legacy/g' makefile \
    && make veryclean \
    && make statemod; exit 0

# `; exit 0` above hides compile failures, so check the executables the notebooks call exist
RUN test -x /usr/src/statemodify/statemod_gunnison_sjd/src/main/fortran/statemod-17.0.3-gfortran-lin-64bit-o3 \
    && test -x /usr/src/statemodify/statemod_upper_co/src/main/fortran/statemod

RUN chmod -R 777 /usr/src/statemodify

# install the msdlive plugin in order for the msdlive labs extension to discover it via entry points and
# copy the files to users home dir instead of using the exisitng symlink
COPY msdlive_hooks /srv/jupyter/extensions/msdlive_hooks
RUN pip install /srv/jupyter/extensions/msdlive_hooks

# copy the notebooks to the container
COPY notebooks /home/jovyan/notebooks
