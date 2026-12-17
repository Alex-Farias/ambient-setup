# desc: Rust estável (cargo, rustc, rustfmt, clippy)
# aliases: cargo rustc
# needs: c
# hosts: static.rust-lang.org
# check: cargo --version && rustc --version
# rustup fica em /opt/rust. Os atalhos apontam para o toolchain direto (não para
# os proxies do rustup, que precisariam de RUSTUP_HOME, e o jail limpa o env).
curl -fsSL https://sh.rustup.rs | env RUSTUP_HOME=/opt/rust CARGO_HOME=/opt/rust \
  sh -s -- -y --no-modify-path --profile minimal -c rustfmt -c clippy
link /opt/rust/toolchains/*/bin/*
