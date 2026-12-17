# desc: Python 3 com venv, pip e uv (o python3 em si já vem na base)
# aliases: py uv
# hosts:
# check: python3 -m venv --help >/dev/null && uv --version
apt_install python3-venv python3-pip python3-dev
# uv: binário no PATH fixo do jail; config em /etc (o jail limpa o env).
curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR=/usr/local/bin UV_NO_MODIFY_PATH=1 sh
mkdir -p /etc/uv && printf 'link-mode = "copy"\n' > /etc/uv/uv.toml
