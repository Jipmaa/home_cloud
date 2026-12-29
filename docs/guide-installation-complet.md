# Guide complet d’installation du cloud familial

Ce guide décrit l’installation entière, dans l’ordre, sur le PC Windows de préparation, le Raspberry Pi 5, le téléphone de chaque membre et le futur portable Linux de sauvegarde. Il s’appuie sur les fichiers de ce dépôt. Les valeurs en MAJUSCULES entre chevrons sont à remplacer par les valeurs réelles; ne copie jamais un placeholder dans une commande destructive.

## Vue d’ensemble

| Appareil | Rôle | Doit rester allumé ? |
|---|---|---|
| PC Windows actuel | Préparer la carte du Pi, conserver le dépôt et le gestionnaire de mots de passe | Non |
| Raspberry Pi 5 | Serveur Nextcloud, PostgreSQL, Redis, Tailscale et émetteur des sauvegardes | Oui, avec Internet et onduleur |
| HDD USB 2 To du Pi | Fichiers et photos Nextcloud | Connecté en permanence |
| Téléphone/ordinateur de chaque membre | Accès à Nextcloud sur Tailscale et envoi de photos | Tailscale actif pendant l’accès |
| Futur portable Linux + HDD 2 To | Cible distante des snapshots Restic | Allumé, éveillé, connecté à Tailscale et disque monté la nuit |

Le portable n’est pas un deuxième Nextcloud. Il contient l’historique chiffré Restic. Il n’y a pas encore de copie hors ligne indépendante; prévois-en une si tu veux protéger les photos contre la perte simultanée des deux machines.

Le service sera privé sur Tailscale. Aucun port ne doit être redirigé sur la box, et Tailscale Funnel doit rester désactivé. Cela réduit fortement l’exposition Internet; aucun montage ne garantit une sécurité absolue ni une protection contre tous les incidents d’un appareil déjà compromis.

## 0. Préparer les informations et le matériel

### Matériel à réunir

- Raspberry Pi 5 et alimentation USB-C adaptée. Pour un Pi 5 avec périphériques USB, Raspberry Pi recommande une alimentation 5 V / 5 A.
- Refroidissement et boîtier adaptés au Pi 5.
- Un support système distinct du HDD de données : carte microSD de bonne qualité et endurance, ou SSD USB si tu en choisis un. Le système, PostgreSQL, Redis et les volumes Docker résident sur ce support; le HDD de 2 To contient le répertoire de données Nextcloud.
- HDD USB 2 To du Pi et son boîtier/câble d’alimentation. Vérifie si le boîtier est alimenté séparément ou par USB.
- Un onduleur avec batterie, prises adaptées et liaison USB que NUT sait surveiller. Il devra alimenter le Pi et le HDD; ajoute box/ONT et routeur si tu veux conserver l’accès distant pendant une coupure.
- Plus tard : portable Linux, HDD USB 2 To et, idéalement, alimentation permanente pendant les fenêtres de sauvegarde.

Ne dimensionne pas l’onduleur uniquement sur le Pi : compte les blocs d’alimentation et les pointes de démarrage du HDD, et éventuellement celles de la box et du routeur. Vérifie le modèle exact dans la liste de compatibilité NUT avant l’achat. Le guide [UPS](ups.md) donne les critères et les essais à faire.

### Valeurs à noter sur papier ou dans un gestionnaire de mots de passe

Ne mets jamais ces valeurs dans Git, une capture d’écran publique ou un message de famille :

1. Identifiant et mot de passe de l’administrateur Nextcloud.
2. Mot de passe PostgreSQL, mot de passe Redis et mot de passe administrateur Nextcloud : trois secrets différents.
3. Nom Tailscale complet du Pi et, plus tard, du portable.
4. UUID du HDD du Pi et, plus tard, UUID du HDD du portable.
5. Mot de passe Restic, avec une copie de récupération séparée du Pi.
6. Empreinte de clé d’hôte SSH du portable.

## 1. Préparer la carte du Pi sur le PC Windows

1. Télécharge et installe Raspberry Pi Imager depuis la [documentation Raspberry Pi](https://www.raspberrypi.com/documentation/computers/imager.html).
2. Insère la carte microSD destinée au système. Vérifie sa lettre et sa capacité dans Windows : l’écriture efface la carte sélectionnée.
3. Dans Imager, choisis **Raspberry Pi 5**, puis **Raspberry Pi OS Lite (64-bit)**. La variante Lite est suffisante pour Docker et le serveur.
4. Dans les options de personnalisation, choisis un nom d’hôte tel que `nextcloud-pi`, crée l’utilisateur Linux `cloudadmin`, choisis un mot de passe unique, règle le pays/clavier sur France et configure le réseau si tu utilises le Wi-Fi.
5. N’active pas une redirection de port sur la box. Pour le premier accès, privilégie un écran/clavier local; si tu actives SSH temporairement dans Imager, garde-le sur le réseau local uniquement jusqu’à Tailscale.
6. Lance l’écriture et laisse Imager vérifier la carte. Éjecte-la proprement.

Raspberry Pi Imager est l’outil recommandé par Raspberry Pi et permet de préconfigurer le système, le compte et le réseau avant le premier démarrage ([Raspberry Pi Imager](https://www.raspberrypi.com/documentation/computers/imager.html)).

## 2. Démarrer et mettre à jour le Raspberry Pi

1. HDD de données débranché, insère la carte système dans le Pi.
2. Branche Ethernet si possible, puis alimentation. Connecte un écran et un clavier pour le premier démarrage si tu n’as pas activé SSH dans Imager.
3. Connecte-toi comme `cloudadmin`, puis exécute :

```bash
sudo apt update
sudo apt full-upgrade
sudo reboot
```

4. Après le redémarrage, reconnecte-toi et vérifie :

```bash
hostnamectl
uname -m
cat /etc/os-release
```

`uname -m` doit indiquer une architecture 64 bits comme `aarch64`. Note le nom d’hôte final.

5. Si un serveur SSH OpenSSH temporaire a été activé pour l’installation, désactive-le après avoir vérifié l’accès Tailscale à l’étape 5 :

```bash
sudo systemctl disable --now ssh
```

Ne fais pas cela avant d’avoir un autre accès d’administration qui fonctionne.

## 3. Identifier et préparer le HDD de données du Pi

Cette étape efface le disque choisi. Si le HDD contient des fichiers à garder, arrête-toi et copie-les ailleurs avant de continuer.

1. Connecte le HDD au Pi et liste les disques :

```bash
lsblk -o NAME,PATH,SIZE,MODEL,SERIAL,FSTYPE,UUID,MOUNTPOINTS
sudo blkid
ls -l /dev/disk/by-id/
```

2. Repère le HDD par **modèle, numéro de série et capacité**. N’utilise pas seulement `/dev/sda` : ce nom peut changer. Le support système ne doit jamais être sélectionné.
3. Note son chemin stable complet, par exemple `/dev/disk/by-id/usb-MODELE_SERIE-0:0`. Dans la commande ci-dessous, remplace la valeur par le chemin constaté et vérifie une dernière fois `lsblk` :

```bash
DISK='/dev/disk/by-id/REMPLACER_PAR_LE_HDD_VERIFIE'
readlink -f "$DISK"
lsblk -o NAME,PATH,SIZE,MODEL,SERIAL,FSTYPE,UUID,MOUNTPOINTS "$(readlink -f "$DISK")"
```

4. **Ne poursuis que si le modèle, le numéro de série et la capacité affichés correspondent tous au HDD de données.** Démonte ses partitions si elles sont montées. Crée une table GPT et une partition avec `fdisk` :

```bash
sudo fdisk "$DISK"
```

Dans `fdisk`, tape `g` puis Entrée pour créer une table GPT, `n` puis Entrée aux questions de numéro, premier secteur et dernier secteur pour prendre tout le disque, puis `w` puis Entrée pour écrire. Cette étape détruit la table de partition existante. Si tu as le moindre doute, tape `q` avant `w` pour quitter sans écrire.

5. Relis le résultat; identifie la partition créée. Le nom peut finir par `-part1` sous `/dev/disk/by-id`, ou par `1` sous `/dev/sdX` : vérifie avec `lsblk`, ne le devine pas.

```bash
lsblk -o NAME,PATH,SIZE,MODEL,SERIAL,FSTYPE,UUID,MOUNTPOINTS
```

6. **Dernière vérification destructive** : définis `PARTITION` avec le chemin exact de cette partition, puis confirme une dernière fois qu’elle appartient au HDD voulu. Formate-la en ext4 :

```bash
PARTITION='/dev/disk/by-id/REMPLACER_PAR_LA_PARTITION_VERIFIEE'
lsblk -o NAME,PATH,SIZE,MODEL,SERIAL,FSTYPE,UUID,MOUNTPOINTS "$PARTITION"
sudo mkfs.ext4 -L nextcloud-hdd "$PARTITION"
```

`mkfs.ext4` efface les données de la partition. Ne l’exécute pas si le chemin, le numéro de série ou le disque affiché n’est pas exactement celui attendu.

7. Crée le point de montage, récupère l’UUID de la partition et note-le :

```bash
sudo install -d -m 755 /srv/nextcloud-hdd
sudo blkid "$PARTITION"
```

8. Édite `/etc/fstab` :

```bash
sudoedit /etc/fstab
```

Ajoute une seule ligne, en remplaçant l’UUID :

```fstab
UUID=UUID_REEL_DU_HDD  /srv/nextcloud-hdd  ext4  defaults,nofail,x-systemd.device-timeout=30  0  2
```

9. Monte et contrôle le disque :

```bash
sudo mount -a
findmnt /srv/nextcloud-hdd
df -hT /srv/nextcloud-hdd
```

La source affichée par `findmnt` doit être la partition du HDD, avec le bon UUID et `ext4`.

10. Crée le répertoire de données Nextcloud et attribue-le à l’UID/GID `33` utilisé par `www-data` dans l’image du projet :

```bash
sudo install -d -o 33 -g 33 -m 750 /srv/nextcloud-hdd/ncdata
sudo -u '#33' test -w /srv/nextcloud-hdd/ncdata
```

La deuxième commande doit se terminer sans erreur.

## 4. Installer Docker et les fichiers du projet sur le Pi

1. Installe Git et les utilitaires nécessaires :

```bash
sudo apt install -y ca-certificates curl git openssh-client python3 util-linux
```

2. Installe Docker Engine depuis le dépôt officiel Docker pour Debian/Raspberry Pi OS. Ces commandes supposent que `VERSION_CODENAME` correspond à une version Debian prise en charge par Docker; vérifie d’abord `/etc/os-release`. Ne mélange pas des paquets Docker de plusieurs dépôts :

```bash
sudo apt update
sudo apt install -y ca-certificates curl
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/debian/gpg \
  -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
sudo tee /etc/apt/sources.list.d/docker.sources >/dev/null <<EOF
Types: deb
URIs: https://download.docker.com/linux/debian
Suites: $(. /etc/os-release && echo "$VERSION_CODENAME")
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io \
  docker-buildx-plugin docker-compose-plugin
sudo systemctl enable --now docker
sudo docker version
sudo docker compose version
```

Docker documente ces étapes et les versions Debian compatibles dans son [guide Debian](https://docs.docker.com/engine/install/debian/) et son [guide Compose Linux](https://docs.docker.com/compose/install/linux/). Si le dépôt ne fournit pas de paquets pour le codename affiché par le Pi, arrête-toi et suis la page Docker correspondant à la version de Raspberry Pi OS; ne remplace pas le codename au hasard. N’ajoute pas l’utilisateur `cloudadmin` au groupe `docker`, qui donne des privilèges équivalents à root.

3. Installe Restic depuis le dépôt officiel de la distribution, si disponible :

```bash
sudo apt install -y restic
restic version
```

Si le dépôt de ta version de Raspberry Pi OS ne fournit pas Restic, suis les [instructions d’installation officielles Restic](https://restic.readthedocs.io/en/stable/020_installation.html) pour Linux ARM64 et vérifie le checksum du binaire. N’utilise pas un binaire d’origine inconnue.

4. Clone le dépôt dans un emplacement fixe. Le reste de ce guide utilise `/opt/nextcloud-pi` :

```bash
sudo git clone https://github.com/Jipmaa/home_cloud.git /opt/nextcloud-pi
cd /opt/nextcloud-pi
```

Pour mettre à jour les fichiers du projet plus tard, utilise `sudo git -C /opt/nextcloud-pi pull --ff-only` après avoir vérifié le commit attendu.

5. Avant le premier lancement, vérifie les versions des images dans `docker-compose.yml` et `.env.example`. Elles doivent encore recevoir des mises à jour de sécurité et prendre en charge ARM64. Les tags présents dans Git sont des valeurs de préparation et ne doivent pas être considérés éternellement à jour. Pas de tag `latest` en production. La documentation Nextcloud impose une migration d’une version majeure à la fois; le script du projet refuse les sauts de plusieurs versions ([mise à niveau Nextcloud](https://docs.nextcloud.com/server/stable/admin_manual/maintenance/manual_upgrade.html)).

## 5. Installer Tailscale et appliquer la politique

1. Installe Tailscale nativement sur le Pi, pas dans Docker :

```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo systemctl enable --now tailscaled
sudo tailscale up
```

2. Ouvre l’URL d’authentification affichée et connecte le Pi au tailnet dont tu es l’unique Owner/Admin. Vérifie l’appareil dans la console d’administration et approuve-le si l’approbation des appareils est activée.
3. Dans l’administration Tailscale, ouvre **DNS** et active MagicDNS ainsi que les certificats HTTPS pour le tailnet. Vérifie que le nom complet du Pi apparaît dans les Machines.
4. Dans Tailscale **Access controls**, vérifie que `group:famille` est le groupe voulu, qu’il comprend les comptes des membres et qu’il **exclut ton compte Owner**. Active l’approbation de chaque nouvel appareil; active aussi l’approbation des utilisateurs si le tailnet n’utilise pas de provisioning synchronisé.
5. Copie/colle la politique `tailscale/policy.hujson` dans Access controls. Lis les erreurs et fais passer les tests `tests` et `sshTests`. Cette politique permet à la famille TCP 443 vers le Pi, bloque ses autres accès réseau directs, interdit les connexions membre-à-membre et limite SSH au Owner vers le compte Linux `cloudadmin`.
6. Dans la console, attribue au Pi le tag `tag:nextcloud`. Les tags ne doivent être attribués que par le Owner, comme prévu dans la politique. Vérifie dans `tailscale status` que le Pi est connecté et que son nom MagicDNS complet est visible.
7. Note ce nom complet, par exemple `nextcloud-pi.<nom-tailnet>.ts.net`. N’utilise pas un exemple littéral.
8. Sur un autre appareil qui t’appartient, installe Tailscale, connecte ton compte Owner et approuve l’appareil. Vérifie que cette commande fonctionne depuis ton PC :

```powershell
tailscale status
tailscale ssh cloudadmin@NOM_MAGICDNS_COMPLET_DU_PI
```

Si `tailscale ssh` est refusé alors que la règle `ssh` est validée, active le serveur SSH intégré sur le Pi puis réessaie :

```bash
sudo tailscale set --ssh
sudo tailscale status
```

Tailscale SSH doit ouvrir une session sur `cloudadmin`; le compte `root` ne doit pas être une cible permise. Les instructions Tailscale actuelles couvrent l’installation Linux et la commande Serve ([Linux](https://tailscale.com/docs/install/linux), [Serve](https://tailscale.com/docs/reference/tailscale-cli/serve)).

## 6. Configurer `.env` et le garde-fou disque sur le Pi

1. Copie le modèle et protège le fichier :

```bash
cd /opt/nextcloud-pi
sudo cp .env.example .env
sudo chown root:root .env
sudo chmod 600 .env
sudoedit .env
```

2. Renseigne les valeurs réelles dans `.env` :

| Variable | Valeur à mettre maintenant |
|---|---|
| `POSTGRES_PASSWORD` | Secret aléatoire unique |
| `NEXTCLOUD_ADMIN_USER` | Nom d’administration réservé au Owner |
| `NEXTCLOUD_ADMIN_PASSWORD` | Secret aléatoire unique |
| `REDIS_HOST_PASSWORD` | Troisième secret aléatoire unique |
| `NEXTCLOUD_TRUSTED_DOMAINS` | Nom MagicDNS complet du Pi relevé à l’étape 5 |
| `HDD_MOUNT_PATH` | `/srv/nextcloud-hdd` |
| `HDD_MOUNT_UUID` | UUID réel de la partition ext4 du Pi |
| `NEXTCLOUD_DATA_PATH` | `/srv/nextcloud-hdd/ncdata` |
| `NEXTCLOUD_HTTP_PORT` | `8080` |
| `NEXTCLOUD_MIN_FREE_GIB` | `50` au départ; ajuste seulement après avoir défini l’espace à garder libre |
| `NEXTCLOUD_TRUSTED_PROXIES` | Laisse vide jusqu’à ce que l’adresse exacte du proxy Serve soit observée |

Génère chaque mot de passe séparément avec `openssl rand -hex 32` sur le Pi ou un appareil sûr. Copie-les directement dans `.env` puis dans un gestionnaire de mots de passe. Ne réutilise pas la même sortie pour PostgreSQL, Redis et Nextcloud. Les champs du portable peuvent rester en placeholders tant qu’il n’existe pas; ne lance pas `validate-env.sh --backup` avant de les avoir renseignés.

3. Vérifie que le HDD et le fichier de configuration sont valides :

```bash
cd /opt/nextcloud-pi
sudo ./scripts/validate-env.sh
sudo ./scripts/check-storage-mount.sh
sudo docker compose --env-file .env config -q
```

La validation doit réussir. `check-storage-mount.sh` vérifie le montage et UUID mais, avant l’installation initiale, ne demande pas encore `.ocdata`.

4. Installe le garde-fou qui bloque le démarrage de Docker sans ce HDD. Le projet est supposé être dans `/opt/nextcloud-pi`; si tu l’as installé ailleurs, remplace ce chemin dans la commande :

```bash
sudo install -d -m 755 /etc/systemd/system/docker.service.d
sudo tee /etc/systemd/system/docker.service.d/nextcloud-storage.conf >/dev/null <<'EOF'
[Service]
ExecStartPre=/opt/nextcloud-pi/scripts/check-storage-mount.sh
EOF
sudo systemctl daemon-reload
sudo systemd-analyze verify docker.service
sudo systemctl restart docker
sudo systemctl is-active docker
```

Si Docker ne redémarre pas, ne supprime pas le garde-fou pour contourner l’erreur. Lis `sudo journalctl -u docker -b`, `findmnt` et `sudo ./scripts/check-storage-mount.sh`; corrige le montage ou l’UUID.

## 7. Démarrer Nextcloud et configurer HTTPS privé

1. Depuis `/opt/nextcloud-pi`, lance les services :

```bash
sudo docker compose up -d
sudo docker compose ps
sudo ./scripts/healthcheck.sh
```

2. Confirme que le port local n’écoute que sur loopback :

```bash
sudo ss -ltnp | grep ':8080'
```

Le bind attendu est `127.0.0.1:8080`, pas `0.0.0.0:8080` ni `[::]:8080`.

3. Active Tailscale Serve vers ce port local :

```bash
sudo tailscale serve --bg http://127.0.0.1:8080
sudo tailscale serve status
```

N’active pas Funnel. Depuis un appareil de famille approuvé sur Tailscale, ouvre `https://NOM_MAGICDNS_COMPLET_DU_PI`. Le certificat HTTPS doit être valide. L’accès Nextcloud ne fonctionne pas lorsque Tailscale est déconnecté.

4. Configure `TRUSTED_PROXIES` précisément. Ne mets pas une plage privée large. Pendant qu’un appareil de famille ouvre `/status.php`, observe les logs Apache du conteneur et relève l’adresse source exacte présentée au conteneur :

```bash
cd /opt/nextcloud-pi
sudo docker compose logs --since=2m app
```

Définis alors `NEXTCLOUD_TRUSTED_PROXIES=<IP_EXACTE_OBSERVEE>` dans `.env`, redémarre l’app et vérifie que Nextcloud l’a chargée :

```bash
sudo docker compose up -d app cron
sudo docker compose exec -u www-data app php occ config:system:get trusted_proxies
sudo ./scripts/healthcheck.sh
```

Si aucun IP de proxy fiable n’est identifiable, n’ajoute pas de valeur au hasard. Consulte la procédure [installation](installation.md) et les docs de l’image Nextcloud. Nextcloud exige une liste de proxys approuvés précise afin d’éviter la falsification des IP client ([documentation Nextcloud](https://docs.nextcloud.com/server/stable/admin_manual/configuration_server/reverse_proxy_configuration.html), [variables de l’image Docker](https://hub.docker.com/_/nextcloud/)).

5. Dans Nextcloud, connecte-toi avec l’utilisateur administrateur défini dans `.env`. Termine l’assistant si demandé. Vérifie le domaine approuvé, HTTPS et la page **Paramètres d’administration → Vue d’ensemble**.
6. Crée un compte individuel par membre de la famille; personne ne partage le compte administrateur. Choisis des quotas adaptés en gardant de l’espace pour la croissance et les versions sauvegardées. Active l’authentification à deux facteurs si les clients choisis la prennent en charge.
7. Sur chaque téléphone, installe l’application Tailscale et l’application officielle Nextcloud. Connecte d’abord Tailscale avec le compte du membre, fais approuver l’appareil par le Owner, puis connecte Nextcloud à `https://NOM_MAGICDNS_COMPLET_DU_PI`. Active le chargement automatique de la pellicule dans le compte individuel. Teste quelques photos et vérifie leur présence sur le serveur avant de supprimer des originaux.

Taildrop sert aux transferts entre appareils personnels du même utilisateur selon Tailscale; il ne dépose pas directement les fichiers dans Nextcloud sur le Pi. Pour la famille, l’envoi normal se fait dans l’application Nextcloud via HTTPS.

## 8. Configurer l’onduleur et tester le redémarrage du Pi

Fais ces étapes avant de confier des photos irremplaçables au serveur.

1. Choisis un modèle dont la compatibilité NUT est confirmée et dont la puissance couvre Pi, boîtier HDD et éventuellement box/ONT et routeur.
2. Branche les appareils aux prises secourues de l’onduleur. Branche son câble de données USB au Pi.
3. Installe/configure NUT selon le modèle précis et le pilote de la liste de compatibilité. Configure le Pi en système surveillant primaire et une extinction propre lorsque le niveau batterie ou l’autonomie de sécurité est atteint. Les valeurs dépendent du modèle et de la charge mesurée; ne copie pas un seuil générique.
4. Vérifie les services NUT et l’état batterie avant de couper le secteur. Fais le test sous supervision : coupe le secteur brièvement, confirme la détection batterie, remets le secteur; puis planifie un autre test où NUT déclenche une extinction propre.
5. Confirme le retour automatique des prises après retour secteur et le démarrage du Pi. Vérifie ensuite :

```bash
systemctl is-active docker tailscaled
sudo docker compose ps
sudo tailscale serve status
sudo ./scripts/healthcheck.sh
sudo ./scripts/check-storage-mount.sh --require-marker
```

Ne coupe jamais l’alimentation brutalement comme test tant que le serveur ne possède pas une sauvegarde vérifiée.

## 9. Préparer le futur portable de sauvegarde

Cette phase commence quand tu as le portable, son Linux et son HDD. Les commandes ci-dessous sont celles des distributions Debian/Ubuntu (`apt`). Pour une autre distribution, remplace-les par les paquets et chemins officiels équivalents, puis note les chemins exacts avant de continuer. Garde le portable éveillé et son HDD monté pendant la fenêtre nocturne; règle l’alimentation pour suspendre le moins possible lorsqu’il est branché et ne ferme pas son capot pendant les sauvegardes.

### 9.1 Installer Linux, Tailscale et OpenSSH

1. Installe une distribution Linux maintenue et mets-la à jour. Crée un compte d’administration local personnel.
2. Vérifie architecture, version et horloge :

```bash
uname -m
cat /etc/os-release
timedatectl
sudo timedatectl set-timezone Europe/Paris
```

3. Installe Tailscale selon ses [instructions Linux officielles](https://tailscale.com/docs/install/linux), connecte le portable au même tailnet comme appareil du Owner, puis fais-le approuver :

```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo systemctl enable --now tailscaled
sudo tailscale up
```

Dans la console Tailscale, attribue-lui `tag:backup`. La politique du dépôt autorise alors uniquement le Pi tagué `tag:nextcloud` à joindre SSH TCP 22 sur ce portable. Note son nom MagicDNS complet.
4. Installe OpenSSH Server et utilitaires sur Debian/Ubuntu :

```bash
sudo apt update
sudo apt install -y openssh-server util-linux
sudo systemctl enable --now ssh
sudo systemctl status ssh
```

6. Sur la console locale du portable, installe et active UFW avec refus des connexions entrantes hors Tailscale. N’applique pas cette étape par la seule session distante dont tu dépends :

```bash
sudo apt install -y ufw
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow in on tailscale0
sudo ufw allow 41641/udp
sudo ufw enable
sudo ufw status verbose
```

La règle `tailscale0` laisse le filtrage des ports de service à la politique Tailscale; cette politique n’autorise que le Pi vers TCP 22 du tag backup. Le refus entrant empêche l’accès SSH ordinaire depuis le Wi-Fi/Ethernet local ou Internet. Tailscale documente ce modèle UFW pour Ubuntu ([guide UFW](https://tailscale.com/docs/how-to/secure-ubuntu-server-with-ufw)).

7. Dans le routeur, ne crée aucune redirection de port 22. Vérifie qu’aucun autre service d’accès distant public n’a été activé.

### 9.2 Préparer le HDD du portable

Répète la procédure destructive de l’étape 3 sur le portable, en identifiant le **HDD du portable** par son modèle, son numéro de série et sa capacité. Ne réutilise pas le chemin de partition du Pi.

Choisis par exemple `/srv/nextcloud-backup` comme point de montage. Formate en ext4 seulement après confirmation manuelle du bon disque, monte par UUID dans `/etc/fstab`, puis vérifie `findmnt` et `df -hT`. Crée le futur dépôt sous ce point, jamais dans le home ou sur le disque système :

```bash
sudo install -d -m 755 /srv/nextcloud-backup
# Après avoir ajouté son UUID réel à /etc/fstab :
sudo mount -a
findmnt /srv/nextcloud-backup
sudo install -d -o root -g root -m 755 /srv/nextcloud-backup
```

Note l’UUID et le chemin réel. Si le HDD n’est pas monté, ne crée pas le répertoire Restic sous le point de montage : cela écrirait sur le disque système.

### 9.3 Créer le compte de sauvegarde et limiter sa clé

1. Crée un compte sans privilèges administrateur; donne-lui un mot de passe local fort conservé en sécurité, même si les connexions du Pi utiliseront une clé :

```bash
sudo adduser nextcloud-backup
sudo groups nextcloud-backup
```

Vérifie que `nextcloud-backup` n’est pas membre de `sudo`, `wheel` ou du groupe Docker. Ne lui donne pas le socket Docker.

2. Crée le dépôt avec accès privé à ce compte :

```bash
sudo install -d -o nextcloud-backup -g nextcloud-backup -m 700 \
  /srv/nextcloud-backup/nextcloud-restic
```

3. Laisse l’authentification publique par clé disponible pour OpenSSH et vérifie que le sous-système SFTP est activé dans `/etc/ssh/sshd_config` ou ses fichiers `sshd_config.d`. Valide la configuration avant de recharger :

```bash
sudo sshd -t
sudo systemctl reload ssh
```

4. Quand la clé publique du Pi sera prête, ajoute-la au compte `nextcloud-backup` avec l’option OpenSSH `restrict` en tête de la ligne. `restrict` désactive PTY, forwarding, agent et X11; les commandes distantes de contrôle de montage et le sous-système SFTP doivent continuer à fonctionner. N’ajoute pas `command=` forcé sans réécrire et retester les commandes du script backup.

```bash
sudo install -d -o nextcloud-backup -g nextcloud-backup -m 700 \
  /home/nextcloud-backup/.ssh
sudoedit /home/nextcloud-backup/.ssh/authorized_keys
sudo chown nextcloud-backup:nextcloud-backup \
  /home/nextcloud-backup/.ssh/authorized_keys
sudo chmod 600 /home/nextcloud-backup/.ssh/authorized_keys
```

La ligne finale ressemble à `restrict ssh-ed25519 CLE_PUBLIQUE COMMENTAIRE`; remplace-la par la vraie clé du Pi, sans guillemets ni saut de ligne au milieu.

Après avoir vérifié depuis le Pi que cette clé fonctionne, désactive l’authentification SSH par mot de passe sur ce portable. Sur une installation dédiée Debian/Ubuntu, crée `/etc/ssh/sshd_config.d/60-nextcloud-backup.conf` avec :

```text
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
PubkeyAuthentication yes
```

Valide et recharge depuis la console locale, sans fermer cette session :

```bash
sudo sshd -t
sudo systemctl reload ssh
```

## 10. Relier le Pi au portable et initialiser Restic

### 10.1 Créer la clé SSH du Pi

Sur le Pi :

```bash
sudo install -d -o root -g root -m 700 /root/.ssh
sudo ssh-keygen -t ed25519 -N '' \
  -f /root/.ssh/nextcloud_backup_ed25519
sudo cat /root/.ssh/nextcloud_backup_ed25519.pub
```

Copie cette seule clé publique dans `authorized_keys` du compte portable selon l’étape précédente. La clé privée reste dans `/root/.ssh`, ne sort jamais du Pi et ne va jamais dans Git.

### 10.2 Vérifier et épingler la clé d’hôte du portable

1. Sur le portable, affiche l’empreinte publique SSH :

```bash
sudo ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

2. Note l’empreinte complète dans ton gestionnaire de mots de passe ou sur un canal local sûr.
3. Sur le Pi, en tant que root, récupère la clé publique par MagicDNS et compare explicitement son empreinte avec celle notée sur le portable :

```bash
sudo -i
ssh-keyscan -t ed25519 NOM_MAGICDNS_COMPLET_DU_PORTABLE \
  | ssh-keygen -lf -
```

Les empreintes doivent correspondre caractère par caractère. Si elles diffèrent, n’accepte pas la clé : vérifie nom DNS, appareil et réseau. Une fois identique, ajoute cette clé au fichier `/root/.ssh/known_hosts` (évite les doublons en cas de recommission) :

```bash
ssh-keyscan -t ed25519 NOM_MAGICDNS_COMPLET_DU_PORTABLE \
  >> /root/.ssh/known_hosts
chmod 600 /root/.ssh/known_hosts
```

4. Crée `/root/.ssh/config` avec les valeurs réelles :

```sshconfig
Host NOM_MAGICDNS_COMPLET_DU_PORTABLE
    User nextcloud-backup
    IdentityFile /root/.ssh/nextcloud_backup_ed25519
    IdentitiesOnly yes
    BatchMode yes
    StrictHostKeyChecking yes
```

Puis :

```bash
chmod 600 /root/.ssh/config
ssh -o BatchMode=yes nextcloud-backup@NOM_MAGICDNS_COMPLET_DU_PORTABLE \
  'mountpoint -q /srv/nextcloud-backup && test -d /srv/nextcloud-backup/nextcloud-restic && df -h /srv/nextcloud-backup'
```

La commande doit réussir et `df` doit montrer le HDD du portable. Si SSH présente une question d’acceptation d’empreinte, arrête-toi et vérifie plutôt que de répondre automatiquement `yes`.

### 10.3 Renseigner les variables du projet

Sur le Pi, édite `/opt/nextcloud-pi/.env` et remplace les valeurs concernées :

```dotenv
BACKUP_REMOTE_HOST=NOM_MAGICDNS_COMPLET_DU_PORTABLE
BACKUP_REMOTE_USER=nextcloud-backup
BACKUP_REMOTE_HDD_MOUNT_PATH=/srv/nextcloud-backup
BACKUP_REMOTE_REPOSITORY_PATH=/srv/nextcloud-backup/nextcloud-restic
RESTIC_PASSWORD_FILE=/etc/nextcloud-pi/restic-password
BACKUP_STAGING_DIR=/var/lib/nextcloud-pi-backup/staging
BACKUP_KEEP_LAST=32
BACKUP_KEEP_WITHIN=32d
BACKUP_REMOTE_MIN_FREE_GIB=50
BACKUP_STAGING_MIN_FREE_GIB=10
```

Adapte les deux chemins du portable aux chemins réellement choisis. Le dépôt doit être sous le HDD monté. Vérifie la configuration :

```bash
cd /opt/nextcloud-pi
sudo chmod 600 .env
sudo ./scripts/validate-env.sh --backup
```

### 10.4 Créer le mot de passe Restic et le dépôt chiffré

1. Crée le fichier de mot de passe aléatoire sur le Pi :

```bash
sudo install -d -o root -g root -m 700 /etc/nextcloud-pi
sudo sh -c 'umask 077; openssl rand -hex 32 > /etc/nextcloud-pi/restic-password'
sudo chown root:root /etc/nextcloud-pi/restic-password
sudo chmod 600 /etc/nextcloud-pi/restic-password
```

2. Ajoute séparément ce mot de passe au gestionnaire de mots de passe. Sans lui, un HDD de backup ne permet pas de déchiffrer les snapshots.
3. Initialise Restic une seule fois depuis un shell root du Pi :

```bash
sudo -i
cd /opt/nextcloud-pi
set -a
source .env
set +a
export RESTIC_REPOSITORY="sftp:${BACKUP_REMOTE_USER}@${BACKUP_REMOTE_HOST}:${BACKUP_REMOTE_REPOSITORY_PATH}"
export RESTIC_PASSWORD_FILE
restic init
restic snapshots
exit
```

N’exécute pas `restic init` si le dépôt existe déjà. Confirme d’abord que le portable est monté et que le chemin pointe sous son HDD.

## 11. Faire le premier backup et activer le timer

1. Choisis une période où le cloud peut être indisponible plusieurs heures. Le premier backup lit toute la bibliothèque et le script met Nextcloud en maintenance pendant la capture.
2. Sur le Pi :

```bash
cd /opt/nextcloud-pi
sudo ./scripts/backup.sh
```

3. Vérifie qu’un snapshot `nextcloud` a été créé et que le service n’est pas resté en maintenance :

```bash
sudo docker compose exec -u www-data app php occ status
sudo systemctl status nextcloud-remote-backup.service
```

Pour lister les snapshots, dans un shell root du Pi, réexporte `RESTIC_REPOSITORY` et `RESTIC_PASSWORD_FILE` comme lors de `restic init`, puis exécute `restic snapshots --tag nextcloud`. Ne mets pas ces valeurs secrètes dans l’historique shell.

4. Installe les unités systemd du dépôt. Remplace le chemin du service par `/opt/nextcloud-pi` si c’est l’emplacement utilisé :

```bash
sudo cp /opt/nextcloud-pi/systemd/nextcloud-remote-backup.service \
  /etc/systemd/system/nextcloud-remote-backup.service
sudo cp /opt/nextcloud-pi/systemd/nextcloud-remote-backup.timer \
  /etc/systemd/system/nextcloud-remote-backup.timer
sudoedit /etc/systemd/system/nextcloud-remote-backup.service
sudo systemd-analyze verify \
  /etc/systemd/system/nextcloud-remote-backup.service \
  /etc/systemd/system/nextcloud-remote-backup.timer
sudo systemctl daemon-reload
sudo systemctl enable --now nextcloud-remote-backup.timer
systemctl list-timers nextcloud-remote-backup.timer
```

Le timer vise 03:15 heure locale, avec un délai aléatoire maximal de 10 minutes et rattrapage après arrêt du Pi. Le service retente un échec toutes les 15 minutes. Sur le portable, vérifie le fuseau `Europe/Paris`, la veille, l’état Tailscale et le montage du HDD pendant cette période.

5. Le lendemain, vérifie la réussite et le nouveau snapshot :

```bash
sudo systemctl status nextcloud-remote-backup.timer nextcloud-remote-backup.service
sudo journalctl -u nextcloud-remote-backup.service --since yesterday
```

Les suppressions restent présentes dans les snapshots conservés pendant au moins 32 jours avec la politique actuelle, tant que les backups nocturnes réussissent. Une panne du portable n’ajoute pas de snapshot; le journal n’envoie pas encore de notification.

## 12. Vérifications d’acceptation avant usage familial

Fais cette liste à deux endroits : sur le Pi en SSH Tailscale, puis depuis un appareil famille approuvé.

### Sur le Pi

```bash
cd /opt/nextcloud-pi
sudo ./scripts/validate-env.sh --backup
sudo ./scripts/check-storage-mount.sh --require-marker
sudo ./scripts/healthcheck.sh
sudo docker compose ps
sudo tailscale serve status
systemctl is-active docker tailscaled
systemctl list-timers nextcloud-remote-backup.timer
```

Tous les services requis doivent être actifs/healthy, le montage doit montrer le bon UUID, HTTPS Serve doit être actif et le timer doit avoir une prochaine exécution.

### Depuis un appareil d’un membre

1. Vérifie que Tailscale est connecté et que l’appareil est approuvé.
2. Ouvre `https://NOM_MAGICDNS_COMPLET_DU_PI` et connecte-toi avec le compte Nextcloud personnel.
3. Téléverse une petite photo de test, ouvre-la dans Nextcloud depuis le navigateur, puis vérifie le chargement automatique mobile.
4. Vérifie dans les tests de politique Tailscale que TCP 443 vers `tag:nextcloud` est autorisé, que SSH/HTTP vers le Pi sont refusés à la famille et que les connexions entre membres sont refusées.
5. Déconnecte Tailscale sur cet appareil : Nextcloud ne doit plus être joignable par son nom Tailscale.

### Redémarrage et panne simulée du portable

Après qu’un backup valable existe, redémarre le Pi de façon normale :

```bash
sudo reboot
```

Reconnecte-toi après son retour, vérifie le HDD, Docker, Tailscale, Serve, la santé Nextcloud et le timer. Avec le portable arrêté ou son HDD non monté, un lancement manuel du backup doit échouer sans écrire de dépôt sur le disque système du portable; rallume-le/remonte son HDD puis confirme qu’un nouvel essai réussit.

## 13. Entretien régulier

### Activer les rapports de fonctionnement

Après avoir installé la sauvegarde et activé `nextcloud-remote-backup.timer`, installe les rapports bornés et sans noms de fichiers sur le Pi :

```bash
cd /opt/nextcloud-pi
sudo install -m 755 scripts/monitor.sh /opt/nextcloud-pi/scripts/monitor.sh
sudo install -m 755 scripts/transfer-summary.sh /opt/nextcloud-pi/scripts/transfer-summary.sh
sudo install -m 644 systemd/nextcloud-pi-monitor.service systemd/nextcloud-pi-transfer-summary.service /etc/systemd/system/
sudo install -m 644 systemd/nextcloud-pi-monitor.timer systemd/nextcloud-pi-transfer-summary.timer /etc/systemd/system/
sudo install -d -m 755 /etc/systemd/journald.conf.d
sudo install -m 644 systemd/journald-nextcloud.conf.example /etc/systemd/journald.conf.d/nextcloud-pi.conf
sudo systemd-analyze verify /etc/systemd/system/nextcloud-pi-monitor.service /etc/systemd/system/nextcloud-pi-transfer-summary.service
sudo systemctl daemon-reload
sudo systemctl restart systemd-journald
sudo systemctl enable --now nextcloud-pi-monitor.timer nextcloud-pi-transfer-summary.timer
sudo systemctl start nextcloud-pi-monitor.service nextcloud-pi-transfer-summary.service
```

Toutes les 15 minutes, le Pi journalise l’état global, les états agrégés des conteneurs, HTTPS, l’espace libre de `ncdata`, la RAM disponible, la charge, la température quand `vcgencmd` est disponible, le nombre de pairs Tailscale connus/en ligne et les requêtes HTTP par classe de statut. Le rapport quotidien regroupe par type MIME les fichiers distincts associés aux événements Nextcloud `file_created` et `file_changed` de la veille (heure de Paris). Il ne compte ni les octets ni les téléchargements et ne garantit pas que chaque création correspond à un upload de téléphone réussi. Aucun nom/chemin de fichier, compte, adresse IP, URL ou identité Tailscale n’est ajouté à ces rapports.

Les journaux techniques natifs de Nextcloud, Apache et Docker peuvent contenir des URL ou des informations d’erreur plus détaillées. Ils restent accessibles à root et aux administrateurs Docker; les journaux Docker sont limités par rotation. Le journal système conserve au plus 200 Mio et 90 jours avec le modèle fourni; ajuste `SystemKeepFree=1G` si le système Pi doit garder davantage d’espace libre.

Consulte les rapports :

```bash
sudo journalctl -u nextcloud-pi-monitor.service --since today
sudo journalctl -u nextcloud-pi-transfer-summary.service --since today
sudo systemctl list-timers 'nextcloud-pi-*'
sudo journalctl --disk-usage
```

- Chaque mois : lire `journalctl -u nextcloud-remote-backup.service`, vérifier l’âge du dernier snapshot et l’espace libre des trois systèmes de fichiers (HDD Pi, HDD portable, stockage système Pi).
- Chaque mois : exécuter `restic check` avec `RESTIC_REPOSITORY` et `RESTIC_PASSWORD_FILE` définis dans un shell root. Faire ponctuellement `restic check --read-data-subset=5%` pour lire un échantillon de données. Ces contrôles ne remplacent pas une restauration d’essai.
- Chaque trimestre ou après une mise à jour majeure : faire une restauration d’essai sur une machine et des volumes temporaires séparés. Ne pointe jamais l’essai sur les volumes de production.
- Avant toute mise à jour : lire les notes Nextcloud et vérifier les versions PostgreSQL/Redis ainsi que l’architecture ARM64, puis exécuter `sudo ./scripts/update.sh`. Une mise à jour Nextcloud majeure se fait une majeure à la fois.
- Après une mise à jour : lancer `sudo ./scripts/healthcheck.sh` et vérifier photos, connexion, HTTPS et backup suivant.
- Après changement ou perte d’un appareil famille : désapprouver/révoquer l’appareil dans Tailscale, puis désactiver/réinitialiser son compte Nextcloud et revoir ses partages.
- Pour retrouver un fichier : choisir un snapshot antérieur, extraire le fichier dans un emplacement de récupération à part, l’inspecter, puis le téléverser via Nextcloud. Ne restaure pas directement une ancienne arborescence par-dessus des uploads actuels sans plan de reprise.

Les procédures de panne, de remplacement de HDD et de restauration complète sont dans [recovery.md](recovery.md); les commandes de routine sont dans [maintenance.md](maintenance.md).

## 14. Limites à garder en tête

- Les HDD Pi et portable ont chacun une capacité nominale de 2 To. Restic garde aussi des versions supprimées/modifiées; surveille la capacité et prévois un disque cible plus grand si la photothèque grossit.
- L’UPS doit encore être choisi, contrôlé avec NUT, configuré et testé sur le matériel réel.
- La distribution du portable n’est pas choisie; les paquets, le pare-feu et les réglages de veille décrits avec `apt` sont pour Debian/Ubuntu.
- Le proxy Tailscale Serve doit être identifié depuis le vrai conteneur avant de renseigner `NEXTCLOUD_TRUSTED_PROXIES`.
- Tailscale et Nextcloud peuvent être configurés pour une exposition privée, mais une mise à jour régulière, des appareils approuvés, des secrets uniques, un backup réussi et des essais de restauration restent nécessaires.

## Sources officielles utiles

- [Raspberry Pi Imager](https://www.raspberrypi.com/documentation/computers/imager.html) et [Raspberry Pi OS](https://www.raspberrypi.com/documentation/computers/os.html)
- [Docker Engine pour Debian](https://docs.docker.com/engine/install/debian/) et [Compose sur Linux](https://docs.docker.com/compose/install/linux/)
- [Installer Tailscale sur Linux](https://tailscale.com/docs/install/linux) et [Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve)
- [Proxy inverse Nextcloud](https://docs.nextcloud.com/server/stable/admin_manual/configuration_server/reverse_proxy_configuration.html) et [image Docker Nextcloud](https://hub.docker.com/_/nextcloud/)
- [Mise à niveau Nextcloud](https://docs.nextcloud.com/server/stable/admin_manual/maintenance/manual_upgrade.html)
- [Restic : préparer et utiliser un dépôt](https://restic.readthedocs.io/en/stable/030_preparing_a_new_repo.html), [restauration](https://restic.readthedocs.io/en/stable/050_restore.html) et [rétention](https://restic.readthedocs.io/en/stable/060_forget.html)
- [NUT : documentation et compatibilité](https://networkupstools.org/)
