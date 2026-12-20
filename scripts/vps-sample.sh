#!/bin/bash
# Run once with an SSH destination, or install a copy with a fixed destination.
set -euo pipefail
export LC_ALL=C
install_sample=no
if [[ ${1:-} == --install ]]; then
    shift
    install_sample=yes
fi
arguments=("$@")
identity=
if [[ ${1:-} == -i ]]; then
    if [[ ${2:-} != /* || ! -f $2 ]]; then
        echo "Supply the absolute path to an existing SSH identity after -i." >&2
        exit 2
    fi
    identity=$2
    shift 2
fi

if [[ $# -lt 1 || $# -gt 2 || ! $1 =~ ^([a-zA-Z0-9_][a-zA-Z0-9_.-]*@)?[a-zA-Z0-9_:][a-zA-Z0-9_.:-]*$ ]] ||
   [[ $# == 2 && ( ! $2 =~ ^[1-9][0-9]{0,4}$ || $2 -gt 65535 ) ]]; then
    echo "Usage: bash scripts/vps-sample.sh [--install] [-i /path/to/identity] [user@]host [port]" >&2
    exit 2
fi

if [[ $install_sample == yes ]]; then
    # Test the connection before replacing a working configuration.
    sample=$(/bin/bash "$0" "${arguments[@]}")
    if [[ ! $sample =~ ^v1(\ [0-9]+){6}$ ]]; then
        echo "Unexpected output. Check that the Linux account prints only the sample." >&2
        exit 1
    fi
    dir="$HOME/Library/Application Scripts/local.diskspace.app.sampler"
    mkdir -p "$dir"
    file=$(mktemp "$dir/.vps-sample.XXXXXX")
    trap 'if [[ -f $file ]]; then unlink "$file"; fi' EXIT
    {
        printf '#!/bin/bash\nset --'
        printf ' %q' "${arguments[@]}"
        printf '\n'
        tail -n +2 "$0"
    } > "$file"
    chmod 700 "$file"
    mv -f "$file" "$dir/vps-sample.sh"
    echo "Installed the sampler. Reopen Disk Space and check Monitor VPS in the drive menu."
    exit
fi

# Reuse one private SSH connection across polls. Never prompt for a password or a host key.
options=(-T -a -x -o BatchMode=yes -o StrictHostKeyChecking=yes -o UpdateHostKeys=no
         -o ClearAllForwardings=yes -o ConnectTimeout=7 -o ServerAliveInterval=5
         -o ServerAliveCountMax=2 -o ControlMaster=auto -o ControlPersist=30s
         -o IgnoreUnknown=ChannelTimeout -o ChannelTimeout=session=15s
         -o "ControlPath=~/.ssh/disk-space-%C")
if [[ -n $identity ]]; then options+=(-o IdentitiesOnly=yes -i "$identity"); fi
if [[ $# == 2 ]]; then options+=(-p "$2"); fi

# Send a fixed, read-only command to the login shell. Nothing is installed on Linux.
exec /usr/bin/ssh "${options[@]}" -- "$1" 'sh -s' <<'LINUX'
set -eu
export LC_ALL=C
read -r before < /proc/stat
sleep 1
read -r after < /proc/stat
df -Pk / | awk -v before="$before" -v after="$after" '
    $1 == "MemAvailable:" { available=$2 }
    $1 == "MemTotal:" { memory=$2 }
    FILENAME == "-" && FNR == 2 { free=$(NF-2); disk=$(NF-4) }
    END {
        if (split(before,a) < 9 || split(after,b) < 9 || !memory || !disk || available == "") exit 1
        # user, nice, system, idle, iowait, irq, softirq, steal. Guest time is already counted.
        for (i=2; i<=9; i++) {
            delta=b[i]-a[i]
            if (delta < 0) delta=0
            total+=delta
            if (i != 5 && i != 6 && i != 9) busy+=delta
        }
        if (total <= 0) exit 1
        printf "v1 %.0f %.0f %.0f %.0f %.0f %.0f\n", busy, total, available, memory, free, disk
    }
' /proc/meminfo -
LINUX
