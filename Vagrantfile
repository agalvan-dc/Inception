Vagrant.configure("2") do |config|
  config.vm.box = "generic/alpine319"

  config.vm.provider :libvirt do |libvirt|
    libvirt.memory = 1024
    libvirt.cpus = 2
  end

  config.vm.network "private_network", ip: "192.168.121.60"

  config.vm.synced_folder ".", "/vagrant", type: "rsync"

  config.vm.provision "shell", inline: <<-SHELL
    # 1. Actualizar repositorios a la última rama estable de Alpine (v3.24)
    sed -i 's/v3\.[0-9]\+/v3.24/g' /etc/apk/repositories
    apk update
    apk upgrade --available

    # 2. Instalar Docker y el plugin de Docker Compose
    apk add --no-cache docker docker-cli-compose

    # 3. Crear enlace simbólico para que funcione tanto 'docker compose' como 'docker-compose'
    ln -sf /usr/libexec/docker/cli-plugins/docker-compose /usr/local/bin/docker-compose

    # 4. Habilitar e iniciar el demonio de Docker en Alpine (OpenRC)
    rc-update add docker default
    service docker start

    # 5. Dar permisos al usuario vagrant para no usar sudo
    addgroup vagrant docker
  SHELL
end
