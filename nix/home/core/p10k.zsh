POWERLEVEL9K_MODE=nerdfont-v3
POWERLEVEL9K_PROMPT_ADD_NEWLINE=false
POWERLEVEL9K_TRANSIENT_PROMPT=always
POWERLEVEL9K_LEFT_PROMPT_ELEMENTS=(${POWERLEVEL9K_LEFT_PROMPT_ELEMENTS:#newline})
POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS=(${POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS:#(newline|taskwarrior)} tasks time)
POWERLEVEL9K_TIME_FORMAT='%D{%I:%M:%S %p}'
POWERLEVEL9K_DIR_CLASSES=()
POWERLEVEL9K_VCS_VISUAL_IDENTIFIER_EXPANSION=
POWERLEVEL9K_COMMAND_EXECUTION_TIME_VISUAL_IDENTIFIER_EXPANSION=
POWERLEVEL9K_TIME_VISUAL_IDENTIFIER_EXPANSION=

zmodload zsh/datetime
zmodload -F zsh/stat b:zstat
typeset -g _tasks_stamp _tasks_due _tasks_inbox _tasks_today

# Overdue or due today (red), then inbox/today as in satisago://.
# Recounted when the task db changes, and every minute as waits and due dates pass.
function prompt_tasks() {
  (( $+commands[task] )) || return
  local db=${XDG_DATA_HOME:-$HOME/.local/share}/task/taskchampion.sqlite3
  local stamp="$(zstat +mtime $db $db-wal 2>/dev/null) $(( EPOCHSECONDS / 60 ))"
  if [[ $stamp != $_tasks_stamp ]]; then
    local t=(task rc.verbose=nothing rc.context=none rc.gc=off)
    _tasks_due=$($t status:pending '( +OVERDUE or +TODAY )' count)
    _tasks_inbox=$($t +in -COMPLETED -DELETED count)
    _tasks_today=$($t '-in -WAITING -COMPLETED ( +READY or +BLOCKED or +SCHEDULED or +delegated )' count)
    _tasks_stamp=$stamp
  fi
  (( _tasks_due )) && p10k segment -f red -t $_tasks_due
  p10k segment -t "$_tasks_inbox/$_tasks_today"
}
