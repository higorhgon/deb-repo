# deb-repo

Repositório apt com os meus apps para Debian 13 e Ubuntu 24.04, compilado pelo
GitHub Actions e publicado numa release por distro:
[`trixie`](../../releases/tag/trixie) e [`noble`](../../releases/tag/noble).
É o irmão do [arch-repo](https://github.com/higorhgon/arch-repo), que faz o
mesmo para o pacman.

| Pacote | App |
|---|---|
| `omajim` | [Omajim](https://github.com/higorhgon/omajim), cliente XMPP em C++/Qt |
| `omapass` | [omapass](https://github.com/higorhgon/omapass), gerenciador de senhas para KeePassXC, pass, Bitwarden e 1Password |
| `omapass-ssh-askpass` | Põe o omapass como o `ssh-askpass` do OpenSSH |

Funciona também nas derivadas: Linux Mint 22, Pop!_OS 24.04 e outras baseadas
no Ubuntu 24.04 usam a release `noble`.

## Uso

Adicione o repositório. O comando escolhe a release da sua distro, e numa
derivada do Ubuntu ele usa o codinome do Ubuntu de base:

```sh
echo "deb [trusted=yes] https://github.com/higorhgon/deb-repo/releases/download/$(. /etc/os-release; echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") ./" |
  sudo tee /etc/apt/sources.list.d/higorhgon.list
```

Depois instale como qualquer pacote:

```sh
sudo apt update
sudo apt install omajim omapass
```

As atualizações chegam pelo `sudo apt update && sudo apt upgrade` de sempre.

Os pacotes ainda não são assinados, por isso o `[trusted=yes]`.

Para remover o repositório:

```sh
sudo rm /etc/apt/sources.list.d/higorhgon.list
sudo apt update
```

### Sobre cada pacote

- **omajim** traz o próprio Qt 6.10 em `/opt/omajim`, como o AppImage. O Qt
  6.4 do Ubuntu 24.04 não compila a QXmpp atual. A senha da conta fica no
  chaveiro do sistema pelo `secret-tool`, do pacote `libsecret-tools`, que já
  vem como recomendado.
- **omapass** usa o Qt da distro. O Botan vai embutido no binário, porque as
  duas distros só têm o Botan 2. Os CLIs dos backends ficam como sugestões:
  `omapass --doctor` mostra o que foi encontrado. O `fd-find` acelera a busca
  de bancos.
- **omapass-ssh-askpass** registra o omapass na alternativa `ssh-askpass`, com
  prioridade acima do `ssh-askpass` do X11 e do `ksshaskpass`. Para trocar:
  `sudo update-alternatives --config ssh-askpass`.

## Como funciona

- `packages.txt` lista os pacotes: o repositório de cada app e o caminho da
  receita nele. A receita fica no repositório do app (`packaging/deb/build`);
  `url#branch` lê de outro branch que não o padrão.
- A receita é um script que roda como root num container limpo da distro. Com
  `--version`, ele só imprime a versão (`1.6.0+r257.gd04ff55`, que conta os
  commits). Com um diretório, instala as dependências de build pelo `apt`,
  compila e deixa os `.deb` nesse diretório. Ele recebe a versão completa em
  `DEB_VERSION` e um diretório de cache em `DEB_CACHE`.
- O workflow roda a cada push aqui, todo dia às 06:00 (horário de Brasília)
  e quando disparado à mão em **Actions → Repositório → Run workflow**. Cada
  distro é um job, num container `debian:13` ou `ubuntu:24.04`.
- `build.sh` compila só os apps cuja versão ainda não está publicada, tira as
  versões antigas e refaz o índice (`Packages` e `Release`). A versão do
  pacote leva a distro no fim (`-1~deb13`, `-1~ubuntu24.04`). Um app que não
  compila não segura os outros: a versão publicada dele fica, e o workflow
  termina com erro apontando qual foi.
- O repositório é "flat": índice e pacotes na mesma pasta, que é o que uma
  release do GitHub consegue servir. Por isso a linha do `sources.list`
  termina em `./`, sem componente (`main`).
- O Qt, a QXmpp e o Botan compilados ficam no cache do Actions, que só é
  salvo quando algo novo foi compilado.

Para incluir um app, crie a receita `packaging/deb/build` no repositório dele
(as do omajim e do omapass servem de modelo) e acrescente uma linha ao
`packages.txt`.

Para testar uma receita na sua máquina, sem o Actions:

```sh
docker run --rm -v "$PWD":/src:ro -v "$PWD/dist":/out debian:13 bash -c '
  apt-get update -qq && apt-get install -y -qq git >/dev/null
  git config --global --add safe.directory "*"
  git clone -q /src /work && /work/packaging/deb/build /out'
```
