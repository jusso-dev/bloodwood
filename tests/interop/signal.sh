# Shared by the scripts that stop a test server. Process ids are used again, so a saved one may belong
# to somebody else by now. Never use pkill or killall here: a pattern can match far more than this.

# Signal the server of a lab folder, if the id in FOLDER.pid is still that server.
signal_lab() { # folder, [signal]
    _pid=$(cat "$1.pid" 2>/dev/null) || return 1
    case $(ps -ww -o command= -p "$_pid" 2>/dev/null) in
        *"bloodwood serve --home $1")
            kill "-${2:-TERM}" "$_pid" || return 1
            # One that is frozen for a test only hears this once it goes on.
            [ "${2:-TERM}" != TERM ] || kill -CONT "$_pid" 2>/dev/null || true
            ;;
        *) return 1 ;;
    esac
}
