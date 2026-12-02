#!/bin/bash
set -e
echo "=== Honeypot SSH Starting ==="
echo "DEBUG: HONEYPOT_PUBKEY_AUTH=[$HONEYPOT_PUBKEY_AUTH]"
echo "DEBUG: HONEYPOT_AUTO_GENERATE_KEYS=[$HONEYPOT_AUTO_GENERATE_KEYS]"
echo "DEBUG: HONEYPOT_USERS=[$HONEYPOT_USERS]"
# Restaurer les clés d'hôte SSH
if [ -d "/etc/ssh-keys" ] && [ "$(ls -A /etc/ssh-keys 2>/dev/null)" ]; then
cp /etc/ssh-keys/ssh_host_* /etc/ssh/ 2>/dev/null || true
chmod 600 /etc/ssh/ssh_host_*_key 2>/dev/null || true
chmod 644 /etc/ssh/ssh_host_*_key.pub 2>/dev/null || true
echo "Restored SSH host keys"
fi
# Assurer que /run/sshd a les bonnes permissions
mkdir -p /run/sshd
chown root:root /run/sshd
chmod 755 /run/sshd
# Assurer que /home existe et est inscriptible
mkdir -p /home
chmod 755 /home
chown root:root /home
# Assurer que les fichiers de log PAM existent
touch /var/log/lastlog /var/log/wtmp /var/log/btmp 2>/dev/null || true
chown root:utmp /var/log/wtmp 2>/dev/null || chown root:root /var/log/wtmp
chown root:root /var/log/btmp /var/log/lastlog 2>/dev/null || true
chmod 664 /var/log/wtmp /var/log/btmp 2>/dev/null || true
chmod 644 /var/log/lastlog 2>/dev/null || true
# Assurer que le répertoire de log honeypot est inscriptible
mkdir -p /var/log/honeypot
chmod 777 /var/log/honeypot
# Définir le nom d'hôte
if [ -n "$HONEYPOT_HOSTNAME" ]; then
hostname "$HONEYPOT_HOSTNAME"
echo "Hostname set to: $HONEYPOT_HOSTNAME"
fi
# Définir le mot de passe root
if [ "$HONEYPOT_PASSWORD_AUTH" = "yes" ]; then
    if [ -n "$HONEYPOT_ROOT_PASSWORD" ]; then
        echo "root:$HONEYPOT_ROOT_PASSWORD" | chpasswd
        echo "Root password set from HONEYPOT_ROOT_PASSWORD"
    else
        ROOT_PASS=$(openssl rand -base64 12)
        echo "root:$ROOT_PASS" | chpasswd
        echo "Root password generated: $ROOT_PASS"
        echo "$ROOT_PASS" > /etc/ssh-keys/root_password.txt 2>/dev/null || true
        chmod 600 /etc/ssh-keys/root_password.txt 2>/dev/null || true
    fi
else
    passwd -l root >/dev/null 2>&1 || true
    echo "Root password disabled (key-only access)"
fi

# Générer sshd_config
echo "Generating sshd_config..."
if [ "$HONEYPOT_PASSWORD_AUTH" = "yes" ]; then
    CHALLENGE_RESPONSE="yes"
    KBD_INTERACTIVE="yes"
else
    CHALLENGE_RESPONSE="no"
    KBD_INTERACTIVE="no"
fi
cat > /etc/ssh/sshd_config << EOF
Port 22
PermitRootLogin $HONEYPOT_PERMIT_ROOT_LOGIN
PasswordAuthentication $HONEYPOT_PASSWORD_AUTH
PubkeyAuthentication $HONEYPOT_PUBKEY_AUTH
ChallengeResponseAuthentication $CHALLENGE_RESPONSE
KbdInteractiveAuthentication $KBD_INTERACTIVE
UsePAM yes
X11Forwarding no
PrintMotd no
AcceptEnv LANG LC_*
Subsystem sftp /usr/lib/openssh/sftp-server
PermitEmptyPasswords no
AllowTcpForwarding no
AllowAgentForwarding no
LogLevel VERBOSE
ClientAliveInterval 60
ClientAliveCountMax 3
StrictModes no
ForceCommand /usr/local/bin/record_session.sh
EOF
echo "sshd_config generated"
# Fonction pour obtenir la clé publique depuis un fichier
get_public_key_from_file() {
    local username=$1
    local key_file="/etc/ssh-keys/public_keys/${username}.pub"
    if [ -f "$key_file" ]; then
        cat "$key_file"
        echo "Loaded public key for $username from ${username}.pub"
    fi
}
# Fonction pour configurer les clés SSH pour un utilisateur
setup_user_keys() {
    local username=$1
    local ssh_dir
    
    if [ "$username" = "root" ]; then
        ssh_dir="/root/.ssh"
    else
        ssh_dir="/home/$username/.ssh"
    fi
    
    echo "DEBUG: Setting up SSH keys for $username in $ssh_dir"
    
    mkdir -p "$ssh_dir"
    chmod 700 "$ssh_dir"
    chown "$username:$username" "$ssh_dir"
    
    local authorized_keys="$ssh_dir/authorized_keys"
    > "$authorized_keys"
    
    if [ "$HONEYPOT_AUTO_GENERATE_KEYS" = "yes" ]; then
        local key_file="/etc/ssh-keys/user_keys/${username}_key"
        
        if [ ! -f "$key_file" ]; then
            echo "Auto-generating SSH keys for $username..."
            ssh-keygen -t ed25519 -f "$key_file" -N "" -C "honeypot-$username" -q
            chmod 600 "$key_file"
            chmod 644 "${key_file}.pub"
            echo "Generated keys for $username"
        else
            echo "Using existing keys for $username"
        fi
        
        if [ -f "${key_file}.pub" ]; then
            cat "${key_file}.pub" >> "$authorized_keys"
            chown "$username:$username" "$authorized_keys"
            chmod 600 "$authorized_keys"
        fi
    else
        local pub_key=$(get_public_key_from_file "$username")
        if [ -n "$pub_key" ]; then
            echo "$pub_key" >> "$authorized_keys"
            chown "$username:$username" "$authorized_keys"
            chmod 600 "$authorized_keys"
        fi
    fi
}
# Configurer les clés SSH root
if [ "$HONEYPOT_PUBKEY_AUTH" = "yes" ]; then
    setup_user_keys "root"
else
    echo "Pubkey auth disabled, skipping root keys"
fi
# Créer les utilisateurs
if [ -n "$HONEYPOT_USERS" ]; then
    IFS=',' read -ra USER_ARRAY <<< "$HONEYPOT_USERS"
    
    for user_entry in "${USER_ARRAY[@]}"; do
        user_entry=$(echo "$user_entry" | xargs)
        username=$(echo "$user_entry" | cut -d':' -f1)
        password=$(echo "$user_entry" | cut -d':' -f2-)
        
        if [ -z "$username" ] || [ -z "$password" ]; then
            continue
        fi
        
        if id -u "$username" >/dev/null 2>&1; then
            echo "User $username already exists, skipping creation"
        else
            useradd -m -s /bin/bash "$username"
            echo "Created user: $username"
        fi
        
        if [ "$HONEYPOT_PASSWORD_AUTH" = "yes" ]; then
            echo "$username:$password" | chpasswd
            echo "Password set/updated for $username"
        fi
        
        if [ "$HONEYPOT_PUBKEY_AUTH" = "yes" ]; then
            setup_user_keys "$username"
        fi
    done
fi
# Supprimer l'utilisateur ubuntu par défaut
if id -u ubuntu >/dev/null 2>&1; then
    userdel -r ubuntu 2>/dev/null || true
    echo "Removed default ubuntu user"
fi
# Sauvegarder les clés d'hôte SSH
cp /etc/ssh/ssh_host_* /etc/ssh-keys/ 2>/dev/null || true
echo "=== Honeypot SSH Ready ==="
echo "Authentication: Password=$HONEYPOT_PASSWORD_AUTH, PubKey=$HONEYPOT_PUBKEY_AUTH"
echo "Auto-generate keys: $HONEYPOT_AUTO_GENERATE_KEYS"
if [ "$HONEYPOT_PUBKEY_AUTH" = "yes" ] && [ "$HONEYPOT_AUTO_GENERATE_KEYS" = "no"]; then
    echo "Loaded public keys:"
    ls -1 /etc/ssh-keys/public_keys/*.pub 2>/dev/null || echo "  (none)"
fi
exec /usr/sbin/sshd -D -e