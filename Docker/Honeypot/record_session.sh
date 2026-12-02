#!/bin/bash
LOGFILE="/var/log/honeypot/session_$(whoami)_$(date +%Y%m%d_%H%M%S).log"
# Préserver le type de terminal
export TERM=${TERM:-xterm-256color}
export COLORTERM=truecolor
# Démarrer script avec shell de connexion
exec /usr/bin/script -q -f "$LOGFILE" -c "exec /bin/bash -l"