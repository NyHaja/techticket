# TechTicket — Runbook de déploiement

> Ce document permet de reconstruire le serveur de production de zéro.
> ⚠️ Ne jamais y écrire de secret (mot de passe, IP publique, contenu de .env).

## 1. Infrastructure

| Élément | Valeur |
|---|---|
| Fournisseur | OVH (VPS) |
| Système | Ubuntu 26.04 LTS (64 bits) |
| Taille | 2 vCPU / 4 Go RAM / 40 Go SSD |
| Localisation | France> |
| Nom d'hôte | techticket-prod |
| Domaine | 15-235-90-108.sslip.io |
| Date de création | 20/10/2026 |

Accès de secours : console KVM et mode rescue dans l'espace client OVH.

## 2. Prérequis (poste local)

- Clé SSH ed25519 générée : `ssh-keygen -t ed25519 -C "<commentaire>"`
- Clé publique ajoutée au serveur lors de sa création

## 3. Première connexion et mise à jour

```bash
ssh ubuntu@<IP_DU_VPS>
sudo apt update && sudo apt full-upgrade -y
sudo timedatectl set-timezone Europe/Paris
sudo hostnamectl set-hostname techticket-prod
# Redémarrer si /var/run/reboot-required existe
```

## 4. Utilisateur administrateur

```bash
sudo adduser <utilisateur>
sudo usermod -aG sudo <utilisateur>
sudo mkdir -p /home/<utilisateur>/.ssh
sudo cp ~/.ssh/authorized_keys /home/<utilisateur>/.ssh/
sudo chown -R <utilisateur>:<utilisateur> /home/<utilisateur>/.ssh
sudo chmod 700 /home/<utilisateur>/.ssh
sudo chmod 600 /home/<utilisateur>/.ssh/authorized_keys
```

✅ Vérification (nouveau terminal) : `ssh <utilisateur>@<IP_DU_VPS>` puis `sudo whoami` → `root`

## 5. Durcissement SSH

Fichier `/etc/ssh/sshd_config.d/01-hardening.conf` :

```
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
AllowUsers <utilisateur>
MaxAuthTries 3
X11Forwarding no
```

> Le préfixe `01-` est volontaire : sshd retient la **première** valeur lue,
> et `50-cloud-init.conf` pourrait sinon réactiver les mots de passe.

```bash
sudo sshd -t
sudo systemctl reload ssh
sudo sshd -T | grep -Ei 'permitrootlogin|passwordauthentication|allowusers|maxauthtries'
```

✅ Vérifications (nouveau terminal, sans fermer la session en cours) :
- `ssh <utilisateur>@<IP>` → OK
- `ssh ubuntu@<IP>` → refusé
- `ssh -o PubkeyAuthentication=no <utilisateur>@<IP>` → refusé

## 6. Pare-feu (ufw)

```bash
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow OpenSSH        # toujours AVANT ufw enable
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw enable
sudo ufw status verbose
```

> ⚠️ Docker contourne ufw pour les ports publiés. En production, seul le
> reverse proxy publie des ports (80/443). PostgreSQL et Redis : aucun port publié.

## 7. fail2ban

```bash
sudo apt install -y fail2ban python3-systemd
```

Fichier `/etc/fail2ban/jail.local` :

```ini
[DEFAULT]
bantime  = 1h
findtime = 10m
maxretry = 5
backend  = systemd

[sshd]
enabled = true
```

```bash
sudo systemctl enable --now fail2ban
sudo fail2ban-client status sshd
```

## 8. Mises à jour de sécurité automatiques

```bash
sudo apt install -y unattended-upgrades
sudo dpkg-reconfigure -plow unattended-upgrades
cat /etc/apt/apt.conf.d/20auto-upgrades   # les deux valeurs doivent être "1"
```

## 9. Docker

Source : documentation officielle « Install Docker Engine on Ubuntu ».

```bash
sudo apt install -y ca-certificates curl
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") stable" \
  | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
```

Rotation des journaux, fichier `/etc/docker/daemon.json` :

```json
{
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" }
}
```

```bash
sudo systemctl restart docker
sudo usermod -aG docker <utilisateur>   # puis se reconnecter
docker run --rm hello-world
docker compose version
```

## 10. Vérifications finales du serveur

- [ ] Connexion SSH par clé uniquement, root et mots de passe refusés
- [ ] `ufw status` : 22, 80, 443 uniquement
- [ ] `fail2ban-client status sshd` : jail actif
- [ ] Mises à jour automatiques actives
- [ ] `docker run --rm hello-world` sans sudo

## 11. Déploiement de l'application

```bash
ssh user@<IP_DU_VPS>

sudo mkdir -p /opt/teckticket
sudo chown nyhaja:nyhaja /opt/techticket
# Si le dépôt est public : 
git clone htts://github.com/NyHaja/teckticket.git /opt/techticket
#Si le dépot git est privé, il faut ajouter une clé ssh privée du serveur en lecture seule dans git puis 
git clone git@github.com:NyHaja/teckticket.git /opt/techticket
###
cd /opt/teckticket    # /opt est l'emplacement conventionnel sous Linux ppour les applications ajoutées à la main.
```
### Lancer la pile
```bash
docker compose -f docker-compose.prod.yml --env-file .env.prod up -d --build

#PUIS
docker compose -f docker-compose.prod.yml --env-file .env.prod ps -a
docker compose -f docker-compose.prod.yml --env-file .env.prod logs web | grep -i ceriticate
```
Tu dois voir `certificate obtained succefully` avec l'émetteur `acme-v02.api.ketsencrypt.org`. C'est une vrai certificat

### Initialiser la production
```bash
read -s -p "Mot de passe admin : " ADMIN_PASSWORD && echo #la saisie est masquée

export ADMIN_PASSWORD   # une variable créee avec `read`n'existe que dans le shell courant. export la transmet aux programme lancés depuis CE shell

docker compose -f docker-compose.prod.yml --env-file .env.prod run --rm \
  -e ADMIN_EMAIL="<ton-email>" \
  -e ADMIN_NAME="<Ton Nom>" \
  -e ADMIN_PASSWORD \
  api node dist/scripts/init-prod.js

unset ADMIN_PASSWORD    # supprime la variable de la mémoire du shell
```

## 12. Dépannage

| Problème | Solution |
|---|---|
| Plus d'accès SSH | Console KVM (espace client OVH), corriger `/etc/ssh/sshd_config.d/01-hardening.conf` ou `ufw` |
| IP bannie par fail2ban | Depuis la console : `sudo fail2ban-client set sshd unbanip <IP>` |

## 13. Journal des opérations

| Date | Action | Par |
|---|---|---|
| 20/10/2026 | Création et sécurisation du serveur | Ny Haja |
| 29/10/2026 | premier déploiement en production | Ny Haja |
| 03/12/2026 | Déploiement continu sur tag (v0.1.1) | Ny Haja |

## 14. Déploiement d'une nouvelle version (CD)

Le déploiement est automatique sur **tag SemVer** : GitHub Actions construit les images, puis lance `scripts/deploy.sh` sur le serveur via SSH.

```
git tag vX.Y.Z → images.yml : image (api, web) → GHCR
               → job deploy (environnement « production ») → ssh deploy@<domaine> X.Y.Z
               → scripts/deploy.sh : pull, up -d, healthcheck HTTPS, rollback auto si échec
```

### Déployer

```bash
git switch main && git pull
git tag vX.Y.Z
git push origin vX.Y.Z
```

Puis dans **Actions** : approuver le job `deploy` (*Review deployments*) et vérifier `✅ Version X.Y.Z en ligne`.

Sur le serveur : `cat /opt/techticket/.env.version` → `TAG=X.Y.Z`.

> ⚠️ `deploy.sh` ne fait pas de `git pull` : une modification de `docker-compose.prod.yml`
> ou du serveur nécessite un `git pull` manuel dans `/opt/techticket` (utilisateur nominatif) **avant** le tag.

### Déployer à la main (secours)

```bash
cd /opt/techticket
./scripts/deploy.sh X.Y.Z
```

Le script :
1. refuse toute version qui n'est pas au format `X.Y.Z` ;
2. écrit `TAG=X.Y.Z` dans `.env.version`, puis `pull` et `up -d` ;
3. vérifie `https://<domaine>/api/health` pendant 2 minutes ;
4. en cas d'échec, revient automatiquement à la version précédente et sort en code 1.

### Revenir à une version précédente (rollback)

```bash
./scripts/deploy.sh <version précédente>      # l'image existe déjà sur GHCR : pas besoin de nouveau tag
```

⚠️ Le rollback ne défait pas les migrations : elles doivent rester compatibles avec la version précédente.

### Fichiers de configuration sur le serveur

| Fichier | Contenu | Droits |
|---|---|---|
| `.env.prod` | secrets (voir `.env.prod.example`) | `nyhaja:techticket` 640 |
| `.env.version` | `TAG=X.Y.Z`, version déployée (écrit par `deploy.sh`) | `nyhaja:techticket` 664 |

Alias pratique (dans `~/.bashrc`, à utiliser depuis `/opt/techticket`) :

```bash
alias dcp='docker compose -f docker-compose.prod.yml --env-file .env.prod --env-file .env.version'
```

### Mise en place (une seule fois)

**Sur le serveur : utilisateur `deploy`**

```bash
sudo groupadd techticket
sudo usermod -aG techticket <utilisateur>
sudo adduser --disabled-password --comment "" deploy
sudo usermod -aG docker,techticket deploy        # ⚠️ groupe docker = équivalent root → clé restreinte ci-dessous

cd /opt/techticket
grep '^TAG=' .env.prod > .env.version && sed -i '/^TAG=/d' .env.prod
sudo chgrp techticket .env.prod .env.version
sudo chmod 640 .env.prod
sudo chmod 664 .env.version
```

Ajouter `deploy` à la ligne `AllowUsers` du fichier de durcissement SSH, puis `sudo sshd -t && sudo systemctl reload ssh`.

**Clé SSH réservée à GitHub Actions**

Sur le poste local : `ssh-keygen -t ed25519 -f ~/.ssh/techticket_ci -C "github-actions-deploy"` (sans passphrase).

Sur le serveur, `/home/deploy/.ssh/authorized_keys` (une seule ligne, aucun espace entre les options) :

```
restrict,command="/opt/techticket/scripts/deploy.sh" ssh-ed25519 AAAA… github-actions-deploy
```

```bash
sudo chown -R deploy:deploy /home/deploy/.ssh
sudo chmod 700 /home/deploy/.ssh
sudo chmod 600 /home/deploy/.ssh/authorized_keys
```

✅ Vérifications depuis le poste local :
- `ssh -i ~/.ssh/techticket_ci deploy@<domaine> X.Y.Z` → `✅ Version X.Y.Z en ligne`
- `ssh -i ~/.ssh/techticket_ci deploy@<domaine> ls` → `❌ Version invalide`
- `ssh -i ~/.ssh/techticket_ci deploy@<domaine>` → `PTY allocation request failed` puis `❌ Version invalide` (aucun shell)

**GitHub : Settings → Environments → `production`**

- Deployment branches and tags : règle de tag `v*`
- Required reviewers : soi-même
- Secrets :

| Secret | Valeur |
|---|---|
| `DEPLOY_HOST` | `<domaine>` (le même nom partout) |
| `DEPLOY_SSH_KEY` | clé privée complète : `Get-Content ~/.ssh/techticket_ci -Raw \| Set-Clipboard` (Windows) |
| `DEPLOY_KNOWN_HOSTS` | sur le serveur : `echo "<domaine> $(cut -d' ' -f1,2 /etc/ssh/ssh_host_ed25519_key.pub)"` |

Une fois les secrets enregistrés et un déploiement réussi, supprimer `techticket_ci` du poste local.

### Dépannage du déploiement

| Message | Cause |
|---|---|
| `Load key …: error in libcrypto` | `DEPLOY_SSH_KEY` abîmée au copier-coller : la recopier avec `-Raw \| Set-Clipboard` |
| `Permission denied (publickey)` | ligne `authorized_keys` mal formée (`sudo ssh-keygen -lf` doit afficher une empreinte), ou `deploy` absent de `AllowUsers` |
| `Host key verification failed` | `DEPLOY_KNOWN_HOSTS` ne commence pas par le même nom que `DEPLOY_HOST` |
| Job `deploy` en attente | approbation requise, ou le tag ne correspond pas à la règle `v*` |
| `❌ Version invalide` | tag hors format `vX.Y.Z` (ex. `v0.2`, `v1.0.0-rc.1`) |
