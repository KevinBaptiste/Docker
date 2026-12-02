# Instruction de construction d'image
# Distribution la plus commune = plus d'attaques
FROM ubuntu:24.04

# empêche invite d'installation
ENV DEBIAN_FRONTEND=noninteractive 
RUN apt-get update && \
    apt-get install -y openssh-server procps openssl && \
    rm -rf /var/lib/apt/lists/*

# Configuration des répertoires
RUN mkdir -p /run/sshd /var/log/honeypot /etc/ssh-keys \
    /var/log /usr/local/bin /etc/ssh-keys/user_keys

# Génération des clés d'hôtes SSH
RUN ssh-keygen -A

# Copie des fichiers + executables et permissions
COPY record_session.sh /usr/local/bin/record_session.sh
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /usr/local/bin/record_session.sh && \
    chmod +x /entrypoint.sh && \
    chmod 777 /var/log/honeypot && \
    chmod 777 /etc/ssh-keys/user_keys

# Fichiers de logs PAM
RUN touch /var/log/lastlog /var/log/wtmp /var/log/btmp && \
    chown root:utmp /var/log/wtmp && \
    chown root:root /var/log/btmp /var/log/lastlog && \
    chmod 664 /var/log/wtmp /var/log/btmp && \
    chmod 644 /var/log/lastlog

# Nettoyage des users par défaut
RUN if id -u ubuntu >/dev/null 2>&1; then \
        userdel -r ubuntu 2>/dev/null || true; \
    fi

# Le port expoé est le 22 et entrypoint.sh est le script de démarrage
EXPOSE 22
CMD ["/entrypoint.sh"]