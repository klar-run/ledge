#!/bin/bash
# Drive a running Ledge from the shell.
#   scripts/ledge.sh notify "Title" "Body" [sf.symbol]
#   scripts/ledge.sh toggle [home|ai|settings]
#   scripts/ledge.sh ask "question"     open the AI tab and ask
#   scripts/ledge.sh timer [seconds]    start/pause the focus timer, or start a short one to hear the alarm
#   scripts/ledge.sh shortcut <action>  do what a global shortcut does: toggle, askAI, formatJSON, timer
#   scripts/ledge.sh demo               show a sample notification
#   scripts/ledge.sh debug              append a state snapshot to ~/Library/Logs/Ledge.log
#   scripts/ledge.sh quit
osascript -l JavaScript - "$@" <<'JS'
ObjC.import('Foundation');
function run(argv) {
  const cmd = argv[0] || 'notify';
  const info = { title: argv[1] || '', body: argv[2] || '', symbol: argv[3] || 'bell.fill' };
  if (cmd === 'notify' && !info.title) info.title = 'Hello';
  $.NSDistributedNotificationCenter.defaultCenter
    .postNotificationNameObjectUserInfoDeliverImmediately('Ledge.' + cmd, $(), $(info), true);
}
JS
