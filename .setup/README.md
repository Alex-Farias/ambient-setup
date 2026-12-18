# .setup — ambiente ai-box

Container genérico para rodar `ai-jail` + `ai-memory` + Claude Code (`--yolo`) em qualquer projeto.

## Máquina nova

```bash
git clone <repo> && cd <repo>/.setup
./setup.sh            # passos 1-5
source ~/.bashrc
```

Requisitos: WSL2 + Docker Desktop (integração WSL ativa) + `openssl`.

## Arquivos

| Arquivo | Função |
|---|---|
| `setup.sh` | roda 1→5 (`./setup.sh 3` roda só o passo 3) e migra a instalação antiga do claude-box |
| `01-build-image.sh` | constrói a imagem `ai-box` |
| `02-test-bwrap.sh` | testa o bubblewrap no container (`BWRAP_OK`) |
| `03-ai-box-function.sh` | funções `ai-box` e `ai-box init` (carregadas pelo `~/.bashrc`) |
| `04-dry-run.sh` | mostra o comando do jail sem iniciar o Claude |
| `05-git-identity.sh` | grava a identidade do git no volume `ai-box-home` (usa `git-identity.env`) |
| `06-collect-telemetry.sh` | coleta a telemetria (Claude Code + ai-memory) dos repos com `.ai-memory.toml` |
| `07-extract-telemetry.py` | extrai um CSV da telemetria, sem o texto das conversas (roda no WSL) |
| `08-homolog-proxy.py` | proxy da homologação (só um caminho, login e logout automáticos) |
| `08-homolog-run.sh` | sobe o proxy, tira a credencial do ambiente e roda o Claude por cima |
| `09-test-tools.sh` | constrói e testa as ferramentas do catálogo (todas ou as indicadas) e apaga o que construiu |
| `tools/` | catálogo de ferramentas: um script por ferramenta (`NN-nome.sh`) |
| `ai-box.toml.example` | modelo do `.ai-box.toml` do projeto (ferramentas, sites liberados, máscaras e pastas de apoio) |
| `SKILLS-ARCHITECTURE.md` | guia de skills do agente para monorepos (SDD + TDD); não é usado pelo ai-box |

## Vindo do claude-box

O projeto se chamava **claude-box**. Depois de atualizar o repo, rode `./setup.sh` e abra um terminal novo (`claude-box` e `claude-box-init` deixam de existir):

- volume `claude-home` → `ai-box-home`: copiado automaticamente (login, sessões, MCP, aprovações do ai-jail e identidade do git). O antigo fica de backup: `docker volume rm claude-home`;
- token `~/.claude-box-token` → `~/.ai-box-token`: copiado automaticamente;
- imagem `claude-box` → `ai-box` (o passo 1 constrói a nova). A antiga pode ser apagada: `docker image rm claude-box`;
- bloco do `~/.bashrc`: trocado pelo passo 3;
- variáveis `CLAUDE_BOX_*` → `AI_BOX_*` (as antigas não são mais lidas: atualize aliases e scripts);
- `claude-box-init` → `ai-box init`.

## Dia a dia

```bash
cd ~/projects/meu-projeto
ai-box init --go --postgres   # cria .ai-memory.toml e grava as ferramentas do projeto
ai-box                 # inicia jail + memory + claude --yolo, com as ferramentas do projeto
ai-box --node          # acrescenta uma ferramenta (ai-box --tools lista todas)
ai-box --mask .env     # esconde um arquivo do agente (--mask-once: só nesta sessão)
ai-box --import ../docs  # pasta de apoio só leitura (--import-once: só nesta sessão)
ai-box --ps            # lista os ai-box abertos e a pasta de cada um
ai-box --rename novo   # renomeia/move a pasta levando o histórico do Claude (--dry-run para ver antes)
ai-box --config        # reajusta as permissões do jail deste projeto (não mexe no .ai-box.toml)
ai-box --show-config   # mostra a aprovação salva e as listas do .ai-box.toml
ai-box --login         # login do Claude fora do jail (--status: só mostra se está logado)
ai-box --mcp-setup     # registra o MCP do ai-memory (uma vez por máquina)
ai-box --local         # modelo local no Ollama (opcional; ver "Modo --local")
```

As flags do ai-box (ferramentas, `--mask`, `--import`) podem vir juntas e em qualquer ordem. O que não for flag do ai-box segue para o Claude (`ai-box --resume`).

A função se recarrega sozinha quando o `03-ai-box-function.sh` muda (git pull): não é preciso `source ~/.bashrc` depois de atualizar o repo.

Um container por projeto: cada projeto abre num container de nome fixo (`ai-box-<pasta>-<hash>`). Se já houver um aberto (ex.: a janela do terminal foi fechada com o Claude aberto, e o container ficou vivo), o `ai-box` pergunta: **[e]** entrar nele (`docker attach`; sair sem fechar: Ctrl-P Ctrl-Q), **[p]** parar e abrir um novo, ou **[c]** cancelar. Antes, um segundo `ai-box` no mesmo projeto travava esperando a memória ("the workstream is held by ...").

Dois projetos ao mesmo tempo: `AI_BOX_MEM=1500m AI_BOX_CPUS=3 ai-box` em cada terminal.

## Renomear ou mover um projeto (`ai-box --rename`)

O histórico do Claude Code (conversas e `memory/`) fica no volume `ai-box-home`, numa pasta com o **caminho** do projeto codificado (`/home/x/projects/app` → `-home-x-projects-app`). Um `mv` comum deixa esse histórico órfão. Rode na raiz do projeto, no WSL, com o ai-box dele fechado:

```bash
ai-box --rename novo --dry-run   # mostra o plano e não faz nada
ai-box --rename novo             # ../novo (só troca o nome)
ai-box --rename ../work/novo     # caminho com "/": a partir da pasta atual
ai-box --rename ~/mono/apps/     # "/" no fim: para dentro (~/mono/apps/<nome-atual>)
```

- **Destino existente:** se estiver vazio, é ocupado (dá para preparar o caminho antes). Se tiver arquivos, o comando avisa e pergunta se junta `[Y/n]`. Nada é sobrescrito: se um arquivo existir dos dois lados com conteúdo diferente, ou se os dois lados forem repositórios git, ele lista e aborta antes de mexer.
- **Vai junto:** o histórico da pasta e das subpastas (no destino, as sessões são juntadas e o `MEMORY.md` recebe as linhas que faltam), a confirmação das listas do `.ai-box.toml` e o `git worktree repair`. Se o histórico falhar, a pasta volta para o lugar.
- **Não muda:** o `.ai-memory.toml`, então o ai-memory segue no mesmo projeto (sem o marcador, o comando avisa: rode `ai-box init` antes). A aprovação do ai-jail é pedida de novo uma vez, e o `history.jsonl` (seta para cima) fica com o caminho antigo.
- **Monorepo:** se o destino estiver dentro de outro repositório git, o comando avisa que o projeto vira um repositório aninhado. Unir os históricos (`git subtree`/`filter-repo`) é um passo à parte.
- **Git:** o histórico não é afetado, porque o `.git` vai junto com a pasta.

## Ferramentas do projeto (`ai-box --go --postgres`)

A imagem base é mínima (git, curl, make, python3, ripgrep, jq). Cada projeto declara o que usa:

```bash
ai-box --go --postgres   # grava tools = ["go", "postgres"] no .ai-box.toml e abre
ai-box                   # próximas vezes: lê o .ai-box.toml e abre com o ambiente pronto
ai-box --redis           # acrescenta: tools = ["go", "postgres", "redis"]
ai-box --no-tools --node # troca tudo: tools = ["node"]
ai-box --no-tools        # só a base
```

- Catálogo (`ai-box --tools`): C/C++, Python (venv, pip, uv), Node.js via nvm (npm, pnpm, yarn, TypeScript), Bun, Deno, Go, Rust, Java (Maven, Gradle), Kotlin, .NET, PHP (Composer), Ruby, Elixir/Erlang, Zig, Lua, Perl, R, Dart, PostgreSQL, MySQL, MariaDB, SQLite, Redis e Terraform. Os nomes alternativos também valem (`--typescript`, `--pg`, `--csharp`...). As dependências entram sozinhas (`--kotlin` traz o Java; `--rust` traz o C).
- Cada combinação vira uma imagem `ai-box-tools:<nomes>`, construída **na primeira vez** (demora alguns minutos) e reaproveitada depois, inclusive por outros projetos com a mesma combinação. Só é refeita quando a base ou o script de uma ferramenta muda. Para forçar: `AI_BOX_REBUILD_TOOLS=1 ai-box`.
- Ferramentas que precisam de sites fora da lista padrão do ai-jail (ex.: Rust → `static.rust-lang.org`, Ruby → `rubygems.org`) os trazem junto; eles entram na mesma confirmação do `allow_sites`.
- Nova ferramenta: um arquivo em `.setup/tools/NN-nome.sh` (veja um existente; o cabeçalho traz desc, aliases, needs, conflicts, hosts e check). Testar: `./09-test-tools.sh nome` (sem nome, testa todas). O teste apaga só o que construiu: as imagens novas e os registros novos do cache de build; o que já existia fica. Para manter tudo: `./09-test-tools.sh --keep nome`.
- **Node via nvm** (`--node`): a LTS vem instalada como padrão. `node`, `npm`, `pnpm`, `yarn`, `tsc` e `tsx` seguem o `.nvmrc` do projeto sozinhos, porque o jail não lê `.bashrc` e o `nvm use` não teria efeito. Versão que falta: `nvm install` dentro da caixa, que grava em `~/.nvm` (persiste entre sessões e projetos) e usa o `nodejs.org`, liberado junto com a ferramenta. A versão do build (em `/opt`, só leitura) sempre tem prioridade sobre o `~/.nvm`, que é gravável e compartilhado. `npm install -g` só funciona nas versões instaladas pelo `nvm install`.
- **Bancos** (`--postgres`, `--mysql`, `--redis`...): só os programas vêm na imagem; não há servidor ligado. O agente sobe o banco dentro do jail e ele morre ao fechar a sessão. Guarde os dados numa pasta do projeto (ex.: `initdb -D .pgdata`, no `.gitignore`): em `/tmp` eles somem, e no HOME ficam visíveis para todos os projetos.
- **Docker:** não há Docker dentro da caixa. O agente lê e edita `Dockerfile` e `docker-compose.yml`, mas `docker build`/`docker compose` você roda no WSL, fora dela.
- Fora por enquanto: Flutter, Swift, Haskell, Scala e MongoDB (pesados ou sem pacote para o Ubuntu 26.04).
- **Projetos que já existiam:** o `./setup.sh` grava neles, uma vez, `tools = ["go", "postgres", "python"]` (o que a imagem antiga tinha), para nada mudar. Ele os encontra pelas aprovações do ai-jail e pelos `.ai-memory.toml` em `~/projects`. Projetos novos começam só com a base.

## Sites liberados e máscaras (`.ai-box.toml`)

Listas por projeto, num arquivo na raiz versionado no git (modelo em `ai-box.toml.example`):

```toml
allow_sites = ["docs.python.org", "exemplo.com:8443"]   # vira --allow-host
mask        = [".env", ".env.*"]                        # vira --mask
```

- Cada site libera também os subdomínios, nas portas 443 e 80 (ou só na porta indicada), além da lista padrão do ai-jail.
- O `ai-box --config` não toca neste arquivo: ele só apaga a aprovação do ai-jail deste projeto. Antes ele apagava também a de projetos com nome parecido (`app` levava junto `app-web`).
- **Confirmação:** o agente pode editar o `.ai-box.toml`. Por isso, sempre que as listas mudam (e no primeiro uso, num clone novo ou depois do `--config`), o `ai-box` mostra o que vai valer e pede `s` antes de abrir. A versão confirmada fica em `~/.config/ai-box/lists/`, no WSL, fora do alcance do agente.
- Máscara pela linha de comando:

  ```bash
  ai-box --mask .env.local          # acrescenta ao mask do .ai-box.toml e abre
  ai-box --mask-once '.env.*'       # só nesta sessão, sem gravar (aspas: o shell não expande o glob)
  ```

  Repetíveis, e aceitam `--mask=X`. O `--mask-once` não pede confirmação, porque esconder arquivo não libera acesso a nada. Como as do arquivo, as máscaras valem também nas pastas de apoio.
- Para um teste rápido sem mexer no arquivo: `AI_BOX_JAIL_FLAGS="--allow-host exemplo.com" ai-box` (só nesta execução).

## Pastas de apoio (`imports` no `.ai-box.toml`)

Pastas da máquina que o agente pode **ler** além do projeto (docs, outro repositório de referência, specs). Somente leitura nas duas camadas: `-v ...:ro` no Docker e `--map` no ai-jail.

```toml
imports = [
  "../docs-api",                     # aparece no mesmo caminho do host
  "~/specs/pagamentos:/apoio/specs", # aparece como /apoio/specs (apelido)
]
```

```bash
ai-box --import ../docs-api        # acrescenta ao imports do .ai-box.toml e abre
ai-box --import-once ../docs-api   # só nesta sessão, sem gravar
```

- Caminho relativo: a partir da pasta do projeto. `~` é o home do WSL.
- As máscaras do projeto (`mask`) valem também dentro de cada pasta de apoio, no mesmo caminho relativo: `.env` esconde `<pasta>/.env`.
- Recusadas: `/`, o home inteiro, pastas do Windows (`/mnt/...`), o projeto e pastas que o contêm ou que estão dentro dele. O apelido precisa ser absoluto e não pode cair em pastas do sistema da caixa (`/usr`, `/etc`, `/home/dev`...).
- Pasta que não existe: só aviso, e o ai-box abre sem ela. No `--import`, porém, nada é gravado.
- Entram na mesma confirmação das outras listas. O `--import-once` pergunta toda vez e não fica registrado.
- Para remover, edite o `.ai-box.toml`. A mudança vale na próxima abertura: um ai-box já aberto mantém as pastas com que abriu.

## O que é compartilhado entre projetos

| | Compartilhado? | Observação |
|---|---|---|
| Imagem de ferramentas (`ai-box-tools:<nomes>`) | sim, entre projetos com a mesma combinação | só programas; cada container usa uma cópia descartável |
| Container | não | um por projeto (`ai-box-<pasta>-<hash>`), apagado ao sair |
| Pasta do projeto | não | a única parte do disco visível ao agente (mais as pastas de apoio, só leitura) |
| HOME (volume `ai-box-home`) | **sim** | login do Claude, `~/.claude`, aprovações do ai-jail, `~/.nvm`. Gravável pelo agente: o que um projeto grava ali, outro vê |
| Servidor do ai-memory | sim | a memória é separada por projeto pelo `.ai-memory.toml` |

O HOME compartilhado é o principal ponto de contato entre projetos: um agente comprometido num projeto pode deixar arquivos lá (configurações do Claude, versões do `nvm install`) que outro projeto usa depois. Zerar: `docker volume rm ai-box-home` (perde login e histórico).

## Modo `--local` (Ollama na GPU)

Opcional. `ai-box --local` roda o Claude Code com um modelo local no Ollama, em vez da nuvem. Sem a flag, `ai-box` continua igual (nuvem, sem GPU, sem Ollama). O ai-jail e o ai-memory seguem ativos nos dois modos.

**Instalação (o Ollama é opcional e não vem por padrão)**

    ./setup.sh --local-yes        # instala o ai-box JÁ com o Ollama (padrão: --local-no)
    ai-box --install-local    # já tem o ai-box? reconstrói a imagem com o Ollama (só a camada do Ollama)

Sem o Ollama a imagem fica como era: menor (~2,4 GB a menos) e sem o `curl | sh` de `ollama.com`. Se você rodar `ai-box --local` numa imagem sem Ollama, ele avisa e manda rodar `--install-local`. Para tirar o Ollama de novo: `./setup.sh 1` (sem `--local-yes`); os modelos do volume `ollama-models` ficam guardados.

**Como usar**

    ai-box --local                                  # modelo padrão: qwen3:8b
    AI_BOX_LOCAL_MODEL=qwen3:14b ai-box --local # trocar de modelo
    ai-box --local --resume                         # argumentos extras vão para o claude

Na primeira vez com cada modelo o `ollama pull` roda sozinho. Os modelos ficam no volume `ollama-models` (`/ollama-models`), compartilhado entre projetos: cada modelo baixa uma vez só.

**Variáveis**

| Variável | Padrão | Para quê |
|---|---|---|
| `AI_BOX_LOCAL_MODEL` | `qwen3:8b` | modelo usado e baixado |
| `AI_BOX_LOCAL_KEEP_ALIVE` | `2m` | tempo do modelo na VRAM após o uso (libera a GPU para o ComfyUI) |
| `AI_BOX_LOCAL_CTX` | `32768` | tamanho do contexto |
| `AI_BOX_MEM` | `6g` no `--local` | teto de RAM do container (3g no modo normal) |
| `AI_BOX_OLLAMA_URL` | vazio | ponto de extensão: se definida, não sobe o Ollama interno e usa essa URL (libere o host em `AI_BOX_JAIL_FLAGS`) |

**Como funciona:** `--gpus all`; o `ollama serve` sobe no container, fora do jail; o jail alcança `127.0.0.1:11434` com `--forward-port 11434` (o mesmo mecanismo do ai-memory); `ANTHROPIC_BASE_URL`, `ANTHROPIC_AUTH_TOKEN` e `ANTHROPIC_API_KEY` entram no jail pelo nome (`--env`). A GPU não vai para o jail.

**Isolamento do modo normal:** o `--local` usa um projeto próprio no ai-memory (`<projeto>-local`, mesmo servidor) e uma config própria do Claude em `~/.claude-local` (sessões, `settings.json`, `.claude.json`), declarando `--harness claude` ao ai-jail. Assim ele não muda a workstream que o `ai-box` normal retoma nem grava o modelo local no `~/.claude`. Não precisa de login.

**Limitações**
- Exige GPU NVIDIA com Docker Desktop (WSL2) e a imagem com Ollama (`--local-yes` ou `ai-box --install-local`).
- O Ollama do WSL (systemd) deve ficar desativado: `systemctl is-enabled ollama`.
- Um projeto local por vez: o Ollama usa a porta 11434 da rede do `ai-memory-server`.
- GPU e VRAM disputadas com o ComfyUI; com pouca VRAM livre o modelo cai parcialmente na CPU (`ollama ps` mostra a divisão).
- Qualidade de um modelo de 8B é bem inferior à do Claude da nuvem; use para tarefas simples.
- As sessões locais ficam em `~/.claude-local` e não entram no `06-collect-telemetry.sh` (que lê o `~/.claude`).
- Não dá para trocar para o Opus dentro do `--local` (`/model`): todas as chamadas vão ao Ollama. Para usar o Claude da nuvem, saia e rode `ai-box`.

## Acesso a uma homologação (só um caminho)

Ligada por padrão quando o `.env` do projeto tem `HOMOLOG_URL=http://192.168.0.12/desenv/` (sem essa linha, nada muda). Também dá para passar `AI_BOX_HOMOLOG_URL=http://192.168.0.12/desenv/ ai-box` (vale também com `--local`) sobe o `08-homolog-proxy.py` no container, fora do jail, em `127.0.0.1:8088`. Ele repassa **só** o caminho da URL (`/desenv` e abaixo) e recusa o resto com 403, inclusive `../` e variações codificadas. O jail recebe apenas `--forward-port 8088` e não ganha acesso à rede local; o agente usa `$HOMOLOG_URL` (`http://127.0.0.1:8088/desenv/`).

- Porta: `AI_BOX_HOMOLOG_PORT` (padrão 8088). Log: `docker exec CONTAINER cat /tmp/homolog-proxy.log`.
- Atalho sugerido no `~/.bashrc`: `alias ai-box-homolog='AI_BOX_HOMOLOG_URL=http://192.168.0.12/desenv/ ai-box'`.
- Login automático: `HOMOLOG_USER` e `HOMOLOG_PASS` no `.env` do projeto (ou no arquivo de `AI_BOX_HOMOLOG_ENV`). O `ai-box` lê só essas duas chaves e as entrega ao proxy por stdin; o proxy faz o login em `login.csp`, guarda a sessão fora do jail e refaz o login quando ela expira. O agente não recebe a senha nem o cookie, e `login.csp` fica bloqueado para ele. O `.env` deve estar no `.gitignore` e no `mask` do `.ai-box.toml`.
- Logout: ao fechar o Claude, o proxy recebe SIGTERM e encerra a sessão no sistema (hyperevent do Caché em `%25CSP.Broker.cls`), evitando o 409 na próxima abertura. Confira em `/tmp/homolog-proxy.log` (`logout: ...`). `kill -9`/queda do Docker não fazem logout.
- Sessão em outro lugar: o proxy não derruba (responde 409); para forçar, `HOMOLOG_FORCE=1`.
- Limitações: tudo o que o agente fizer fica no nome do usuário do `.env`; links absolutos gerados por JavaScript no navegador podem escapar da reescrita e serão bloqueados pelo jail.
