packer {
  required_plugins {
    docker = {
      source  = "github.com/hashicorp/docker"
      version = ">= 1.0.0"
    }
  }
}

source "docker" "lamp" {
  image  = "ubuntu:22.04"
  commit = true

  changes = [
    "EXPOSE 80 3306",
    "CMD [\"/start.sh\"]"
  ]
}

build {
  sources = ["source.docker.lamp"]

  # Installer Apache, PHP, MariaDB, Supervisor
  provisioner "shell" {
    environment_vars = ["DEBIAN_FRONTEND=noninteractive"]
    inline = [
      "apt-get update",
      "apt-get install -y apache2 php libapache2-mod-php php-mysql php-cli php-curl php-mbstring php-xml php-zip mariadb-server supervisor",
      "a2enmod rewrite"
    ]
  }

  # Config MariaDB root, DB et user
  provisioner "shell" {
  inline = [
    "# Démarrer MariaDB temporairement sans auth",
    "mysqld_safe --skip-grant-tables &",
    "sleep 5",

    "# Changer root pour mysql_native_password (MariaDB syntaxe)",
    "mysql -e \"FLUSH PRIVILEGES; ALTER USER 'root'@'localhost' IDENTIFIED VIA mysql_native_password USING PASSWORD('rootpassword'); FLUSH PRIVILEGES;\"",

    "# Créer base et user",
    "mysql -uroot -prootpassword -e \"CREATE DATABASE myapp;\"",
    "mysql -uroot -prootpassword -e \"CREATE USER 'myuser'@'%' IDENTIFIED BY 'mypassword';\"",
    "mysql -uroot -prootpassword -e \"GRANT ALL PRIVILEGES ON myapp.* TO 'myuser'@'%'; FLUSH PRIVILEGES;\"",

    "# Autoriser accès externe",
    "sed -i 's/^bind-address.*/bind-address = 0.0.0.0/' /etc/mysql/mariadb.conf.d/50-server.cnf",

    "# Arrêter serveur temporaire et redémarrer normalement",
    "pkill mysqld",
    "sleep 3",
    "service mariadb start",
    "sleep 3"
  ]
}

  # Page PHP info
  provisioner "shell" {
    inline = [
      "echo '<?php phpinfo(); ?>' > /var/www/html/index.php",
      "rm -f /var/www/html/index.html"
    ]
  }

  # Config Supervisor pour Apache et MariaDB
  provisioner "shell" {
    inline = [
      "mkdir -p /etc/supervisor/conf.d",
      "cat <<EOF > /etc/supervisor/conf.d/lamp.conf",
      "[supervisord]",
      "nodaemon=true",
      "",
      "[program:apache2]",
      "command=/usr/sbin/apache2ctl -D FOREGROUND",
      "autostart=true",
      "autorestart=true",
      "",
      "[program:mariadb]",
      "command=/usr/bin/mysqld_safe",
      "autostart=true",
      "autorestart=true",
      "EOF"
    ]
  }

  # Script de démarrage
  provisioner "shell" {
    inline = [
      "cat <<EOF > /start.sh",
      "#!/bin/bash",
      "exec /usr/bin/supervisord -c /etc/supervisor/supervisord.conf",
      "EOF",
      "chmod +x /start.sh"
    ]
  }

  # Nettoyage
  provisioner "shell" {
    inline = [
      "apt-get clean",
      "rm -rf /var/lib/apt/lists/*"
    ]
  }

  post-processor "docker-tag" {
    repository = "lamp-server"
    tags       = ["latest"]
  }
}