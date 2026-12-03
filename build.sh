#!/usr/bin/env bash
# Compila os pacotes de packages.txt cuja versão ainda não está em $1 e deixa
# em $1 só as versões atuais, com o índice do apt refeito.
# Roda como root num container da distro (debian:13 ou ubuntu:24.04): as
# receitas instalam as dependências de build com o apt.
set -euo pipefail
# O set -e vale também dentro de $(...)
shopt -s inherit_errexit

repo_dir=$(realpath "$1")
script_dir=$(dirname "$(realpath "$0")")
repo_name=${REPO_NAME:-higorhgon}
cache_dir=${DEB_CACHE:-$script_dir/.cache}
work_dir=$(mktemp -d)
expected=()
changed=0

. /etc/os-release
codename=$VERSION_CODENAME
# O sufixo da versão diz para qual distro o pacote foi compilado
case $codename in
trixie) suffix=deb13 ;;
noble) suffix=ubuntu24.04 ;;
*)
	echo "Distro não suportada: $codename" >&2
	exit 1
	;;
esac

# O nome do arquivo como fica na release: o GitHub troca nos anexos o que
# não for letra, número, ".", "-" ou "_" (o "+" e o "~" da versão), e o
# índice tem que apontar para o nome que existe lá
published_name() {
	basename "$1" | sed 's/[^A-Za-z0-9._-]/./g'
}

# Os arquivos publicados de uma versão, de todos os pacotes que a receita gera
files_of_version() {
	local file
	for file in "$repo_dir"/*_"$(published_name "$1")"_*.deb; do
		[[ -e $file ]] && basename "$file"
	done
	return 0
}

# Compila um app; imprime os arquivos dele que ficam no repositório e
# devolve 2 quando compilou algo novo
build_package() {
	local name=$1 url=$2 path=$3 branch=
	# url#branch lê a receita desse branch em vez do padrão
	if [[ $url == *#* ]]; then
		branch=${url#*#}
		url=${url%%#*}
	fi
	# Com o histórico (sem os arquivos antigos): a versão conta os commits
	git clone --quiet --filter=blob:none ${branch:+--branch "$branch"} "$url" "$work_dir/$name" >&2
	cd "$work_dir/$name"

	local version
	version="$("./$path" --version)-1~$suffix"
	if [[ -e $repo_dir/$(published_name "${name}_${version}_amd64.deb") ]]; then
		echo "$name $version já está publicado" >&2
		files_of_version "$version"
		return 0
	fi

	echo "Compilando $name $version" >&2
	local out=$work_dir/$name.out file
	mkdir -p "$out" "$cache_dir/$name"
	DEB_VERSION=$version DEB_CACHE=$cache_dir/$name "./$path" "$out" >&2
	for file in "$out"/*.deb; do
		[[ $(dpkg-deb -f "$file" Version) == "$version" ]] || {
			echo "$file não tem a versão $version" >&2
			return 1
		}
		cp "$file" "$repo_dir/$(published_name "$file")"
		published_name "$file"
	done
	return 2
}

failed=()
while read -r name url path; do
	[[ -z $name || $name == \#* ]] && continue

	echo "::group::$name"
	# Fora de um "||", para o set -e valer dentro da função
	set +e
	output=$(
		set -e
		build_package "$name" "$url" "$path" </dev/null
	)
	status=$?
	set -e
	echo "::endgroup::"
	if ((status == 0 || status == 2)); then
		[[ -n $output ]] && mapfile -t -O "${#expected[@]}" expected <<<"$output"
		((status == 2)) && changed=1
	else
		# Um pacote quebrado não segura os outros: a versão publicada fica
		echo "::error::$name não compilou; mantida a versão publicada"
		failed+=("$name")
		for file in "$repo_dir/$name"_*.deb; do
			[[ -e $file ]] || continue
			mapfile -t -O "${#expected[@]}" expected < <(files_of_version "$(dpkg-deb -f "$file" Version)")
		done
	fi
done <"$script_dir/packages.txt"

# Tira as versões antigas e os pacotes que saíram da lista
for file in "$repo_dir"/*.deb; do
	[[ -e $file ]] || continue
	if [[ " ${expected[*]} " != *" $(basename "$file") "* ]]; then
		rm "$file"
		changed=1
	fi
done

if ((changed)) || [[ ! -e $repo_dir/Release ]]; then
	cd "$repo_dir"
	rm -f Packages Packages.gz Packages.xz Release
	# Repositório "flat": índice e pacotes na mesma pasta, que é o que uma
	# release do GitHub consegue servir. O Filename sem o "./" da frente.
	dpkg-scanpackages --multiversion . /dev/null 2>/dev/null | sed 's|^Filename: \./|Filename: |' >Packages
	gzip -9kn Packages
	xz -kf Packages
	apt-ftparchive \
		-o APT::FTPArchive::Release::Origin="$repo_name" \
		-o APT::FTPArchive::Release::Label="$repo_name" \
		-o APT::FTPArchive::Release::Suite="$codename" \
		-o APT::FTPArchive::Release::Codename="$codename" \
		-o APT::FTPArchive::Release::Architectures="amd64 all" \
		release . >"$work_dir/Release"
	mv "$work_dir/Release" Release
	touch .changed
fi

# O workflow publica o que compilou e só então acusa a falha
if ((${#failed[@]})); then
	printf '%s\n' "${failed[@]}" >"$repo_dir/.failed"
fi
