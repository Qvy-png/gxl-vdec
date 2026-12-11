savedcmd_h13poll.mod := printf '%s\n'   h13poll.o | awk '!x[$$0]++ { print("./"$$0) }' > h13poll.mod
