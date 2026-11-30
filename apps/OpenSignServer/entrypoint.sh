#!/bin/sh
# The self-hosted server image's entrypoint (Dockerhubfile,
# deploy/selfhost/build-images.sh). The files volume is mounted on ./files and
# hides the email templates baked into the image: copy any that are missing
# back from files_seed, never overwriting what's on the volume.
cp -an /usr/src/app/files_seed/. /usr/src/app/files/ 2>/dev/null || true
exec "$@"
