# `ssh host cmd` is not a login shell, so it reads only this file.
# Login shells wait for .zprofile: macOS reorders PATH in between.
if [[ ! -o login && -z ${PROFILE_LOADED:-} ]]; then
    emulate sh -c '. "$HOME/.profile"'
fi
