# Studio config reader. Sourced by bin/studio and the hook scripts (this file is part of the plugin).
# .team/config is data, never code: it is never sourced. Only KEY=value lines with a known KEY are read.
# Values are taken literally: no $ expansion, no command substitution, no globbing. One pair of
# surrounding quotes is removed ('…' or "…"), and '\'' inside single quotes stands for one quote
# (that's how `studio init` writes a value that holds a quote). Anything else on a line is ignored.
STUDIO_CONFIG_KEYS="PROJECT MAIN_BRANCH DEV_COMMAND DEV_PORT DEV_HOSTS MANAGE_DEV TEST_COMMAND BUILD_COMMAND
  CLEAN_BEFORE_DEV APPROVER APPROVAL FLOW LOCAL_GATE COMPACT_AT LOG_KEEP TYPECHECK_COMMAND REVIEW_KINDS
  DEPLOY_CHECK SMOKE_URL"

read_config() { # read_config <file>: sets each known KEY found in the file
  local line key val q="'"
  [ -f "$1" ] || return 1
  # shellcheck disable=SC2086
  unset $STUDIO_CONFIG_KEYS   # nothing comes from the environment
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in [A-Z]*=*) ;; *) continue ;; esac
    key=${line%%=*}; val=${line#*=}
    case "$key" in *[!A-Z_]*) continue ;; esac
    case " $(printf '%s' "$STUDIO_CONFIG_KEYS" | tr '\n' ' ') " in *" $key "*) ;; *) continue ;; esac
    case "$val" in
      \'*\')
        val=${val#\'}; val=${val%\'}
        val=${val//"$q\\$q$q"/$q} ;;
      \"*\") val=${val#\"}; val=${val%\"} ;;
    esac
    printf -v "$key" '%s' "$val"
  done < "$1"
}
