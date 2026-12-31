# `ssh host cmd` is not a login shell, so it reads only this file.
# Login shells wait for .zprofile: macOS reorders PATH in between.
if [[ ! -o login && -z ${PROFILE_LOADED:-} ]]; then
    # In a function, so that nvm.sh does not read a script's own arguments.
    () { emulate sh -c '. "$HOME/.profile"' }
fi
