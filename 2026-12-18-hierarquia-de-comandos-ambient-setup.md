# Design: hierarquia de comandos do ai-box

- **Data:** 2026-12-18
- **Estado:** proposta (nada implementado)
- **Escopo:** interface de linha de comando do `ai-box` (`.setup/03-ai-box-function.sh`), `.ai-box.toml` e catálogo de ferramentas (`.setup/tools/`)

## 1. Contexto

O ai-box cresceu por acréscimos: ações (`--ps`, `--rename`, `--login`), ferramentas (`--go`, `--node`), listas do projeto (`--mask`, `--import`) e modos (`--local`) usam todos a mesma forma, `--nome`. O que não é reconhecido segue para o Claude.

Hoje o parser trata os argumentos assim:

| Tipo | Membros | Posição aceita |
|---|---|---|
| A. Ação que não abre a caixa | `init`, `--ps`, `--rename`, `--login`, `--status`, `--tools`, `--show-config`, `--mcp-setup`, `--install-local` | só 1º argumento |
| B. Ação e depois abre | `--config` | só 1º argumento |
| C. Grava no toml e abre | `--<ferramenta>`, `--no-tools`, `--mask`, `--import` | qualquer, antes de `--` |
| D. Só nesta sessão | `--mask-once`, `--import-once`, `--local`, variáveis `AI_BOX_*` | `-once`: qualquer; `--local`: só 1º |
| E. Repassado ao Claude | o resto | qualquer |

## 2. Problema

1. **Colisão de nomes.** As flags de ferramenta são abertas: todo nome e apelido do catálogo vira `--nome`. Uma ferramenta nova chamada `status`, `local` ou `model` sequestraria um comando do ai-box ou uma flag do Claude sem aviso. Já existe uma colisão real: `--tools` é do ai-box (lista o catálogo) e do Claude (`claude --tools`). Hoje nenhum nome do catálogo colide com as 72 flags do `claude --help` (verificado em 2026-12-18), mas nada impede.
2. **Tipos sem distinção.** Ação, configuração persistente, configuração de sessão e repasse têm a mesma cara; a posição aceita muda por tipo e não está visível.
3. **Sem lugar para comandos das ferramentas.** Não há como pedir "rode `go mod tidy` na caixa" ou "suba o Postgres" sem abrir o Claude e pedir ao agente.
4. **Sem lugar para serviços.** Um container próprio por ferramenta (ex.: Postgres ao lado, em vez de dentro do jail) não teria onde se encaixar.

## 3. Objetivos e não objetivos

**Objetivos**
- Separar os espaços de nomes de forma que colisões sejam impossíveis por construção.
- Dar às ferramentas um lugar para comandos (`run`) e, no futuro, serviços (`svc`).
- Definir **quando** e **com que confiança** cada comando roda.
- Não quebrar o uso atual: as flags de hoje continuam como atalhos.

**Não objetivos**
- Endereçar o Claude como alvo. O repasse implícito de hoje fica como está, sem ser documentado como recurso nem usado como base de design (ver 9.3).
- Implementar os serviços (`svc`) agora: só reservar o lugar na gramática.

## 4. Espaços de nomes

| Espaço | Quem é dono | Exemplos |
|---|---|---|
| **ai-box** | a própria função | `tool`, `mask`, `import`, `run`, `svc`, `init`, `ps`, `rename`, `login`, `status` |
| **ferramenta** | cada script do catálogo | o que vem depois de `run <ferramenta> --` |

O Claude não é um espaço endereçável (ver 9.3).

## 5. Gramática

```
ai-box                                     abre a caixa (como hoje)
ai-box <espaço> <verbo> [args]             ação do ai-box
ai-box run <ferramenta> -- <argv...>       comando dentro do jail, depois sai
ai-box svc <verbo> <ferramenta>            (reservado) serviço em container próprio
```

### 5.1 Espaço do ai-box

```bash
ai-box tool add node postgres     # = ai-box --node --postgres
ai-box tool rm redis              # novo (hoje: só --no-tools ou editar o toml)
ai-box tool ls                    # = ai-box --tools
ai-box tool reset [nomes...]      # = ai-box --no-tools [--nome...]

ai-box mask add .env '.env.*'     # = ai-box --mask .env --mask '.env.*'
ai-box mask rm .env               # novo
ai-box mask once .env.local       # = ai-box --mask-once .env.local

ai-box import add ../docs         # = ai-box --import ../docs
ai-box import rm ../docs          # novo
ai-box import once ../docs        # = ai-box --import-once ../docs

ai-box jail reset                 # = ai-box --config (nome atual engana: não mexe no toml)
ai-box jail show                  # = ai-box --show-config
```

Os verbos são poucos e fixos: `add`, `rm`, `ls`, `once`, `reset`, `show`. Uma ação de leitura (`ls`, `show`) nunca abre a caixa. Uma ação que grava (`add`, `rm`, `reset`) grava e abre, como as flags de hoje, a menos que venha `--no-open` (a decidir, ver 11).

### 5.2 Espaço das ferramentas: `run`

```bash
ai-box run go -- go mod tidy                         # argv simples: exec direto, sem shell
ai-box run node -- bash -c 'npm ci && npm test'      # linha composta: o shell roda DENTRO do jail
ai-box run node -- npm test -- --watch               # o 2º "--" chega intacto ao npm
```

- Sobe o container do projeto com a imagem de ferramentas, entra no jail, executa o argv e sai com o código de saída do comando.
- O nome da ferramenta garante que ela esteja na imagem (soma ao `tools` se faltar, com o mesmo aviso do `tool add`, ou recusa: a decidir, ver 11).
- Mesmo isolamento da sessão normal: mesmas listas, máscaras, pastas de apoio e confirmação.

### 5.3 O separador `--`

`--` é a convenção POSIX/getopt de "fim das minhas opções" (`git checkout --`, `npm run x --`, `cargo run --`, `kubectl exec pod --`). É a fronteira certa porque:

- é reconhecido sem documentação;
- aninha: o ai-box consome só o **primeiro** `--`, e os seguintes chegam intactos ao comando;
- nenhum nome de ferramenta ou flag pode ser `--`.

Limites, e como a gramática lida com eles:

| Limite | Tratamento |
|---|---|
| Não impede o shell de partir a linha: `ai-box run node -- npm ci && npm test` roda `npm test` **no WSL** | linha composta vai sempre em `bash -c '...'`; o ai-box nunca interpreta a string, quem interpreta é o bash dentro do jail |
| Um único alvo por chamada | aceitável: ou se abre a caixa, ou se roda um comando. Comandos fixos ficam no toml (seção 7) |
| Hoje o `--` é repassado ao Claude (`--) endopts=1; args+=("$a")`) | o ai-box passa a **consumir** o `--`. Verificar antes se o repasse atual quebra `ai-box -- --resume` (o Claude pode ler `--resume` como texto do prompt); se quebrar, a correção vem primeiro (fase 0) |

### 5.4 Atalhos (compatibilidade)

Todas as flags atuais continuam valendo, como apelidos da forma hierárquica: `--<ferramenta>`, `--no-tools`, `--tools`, `--mask`, `--mask-once`, `--import`, `--import-once`, `--config`, `--show-config`, `--ps`, `--rename`, `--login`, `--status`, `--mcp-setup`, `--install-local`, `--local`.

Regra para não reintroduzir colisões: **atalho novo só por decisão explícita**, nunca gerado automaticamente a partir do catálogo. As flags `--<ferramenta>` atuais ficam congeladas como apelidos de `tool add`, protegidas pela verificação da seção 8.

## 6. Quando e com que confiança cada comando roda

| Momento | Quem executa | Rede | Confiança | Exige confirmação "s" |
|---|---|---|---|---|
| **build** da imagem de ferramentas | root, fora do jail | aberta | **alta exigida**: o toml é editável pelo agente | sim, como o `allow_sites` |
| **init** (uma vez) | você, no WSL | aberta | média | não (é você digitando) |
| **open** (a cada sessão) | o agente, dentro do jail | só a lista liberada | baixa: igual ao que o agente já pode fazer | não |
| **run** (`ai-box run`) | dentro do jail | só a lista liberada | baixa | não |
| **svc** (reservado) | container ao lado | rede interna; o jail alcança por `--forward-port` (como o ai-memory) | média | sim, ao criar o serviço |

Regra geral: **tudo o que o agente pode escrever e que roda fora do jail precisa de confirmação**, guardada fora do alcance dele (como `~/.config/ai-box/lists/`).

## 7. Comandos declarativos no `.ai-box.toml`

```toml
tools = ["node", "postgres"]

[tools.node]
on_open = "npm ci"                     # dentro do jail, a cada sessão

[tools.postgres]
on_open = "pg_ctl -D .pgdata -l .pgdata/log start"
build   = "..."                        # como root no build: entra na confirmação
```

- `on_open` roda dentro do jail, antes do Claude. Falha: avisa e segue (a decidir, ver 11).
- `build` entra na assinatura da imagem e na confirmação das listas; mudar o texto pede `s` de novo.
- **Requer um leitor de TOML de verdade.** O `awk` de `_ai_box_list` só entende `chave = [listas]`. Opção: `python3 -c 'import tomllib'` (Python 3.11+) no WSL; verificar a versão do Python do WSL antes (ver 11).

## 8. Proteção contra colisões (vale já, antes da hierarquia)

Uma lista de **nomes reservados** no `03-ai-box-function.sh`: os espaços e verbos do ai-box (`tool`, `mask`, `import`, `run`, `svc`, `jail`, `init`, `ps`, `rename`, `login`, `status`, `config`, `local`...) e as flags atuais. O carregamento do catálogo e o `09-test-tools.sh` recusam ferramenta cujo nome ou apelido:

1. esteja na lista reservada; ou
2. coincida com uma flag do `claude --help` (checagem feita pelo `09`, que roda onde o Claude está instalado).

Isso resolve o problema 1 da seção 2 sozinho, mesmo que o resto do design demore.

## 9. Alternativas descartadas

### 9.1 Comandos dentro do nome da flag

```bash
ai-box init --go-<comando> --node-!<comando> --claude-![<linha com &&>]
```

A ideia de hierarquia é a mesma deste documento; a sintaxe não funciona porque o shell interpreta a linha antes do ai-box:

| Problema | Efeito |
|---|---|
| `&&`, `;`, `\|`, `>` e `$(...)` | o bash parte a linha: `--claude-![npm ci && npm test]` roda `npm test]` **no WSL, fora do jail** |
| `!` | expansão de histórico no bash interativo (mesmo entre aspas duplas): `--node-!npm` vira o último comando que começou com `npm` |
| `[` e `]` | caracteres de glob: funcionam só enquanto nenhum arquivo combinar |
| espaços | `--go-mod tidy` chega como duas palavras; `tidy` iria para o Claude |
| hífen no nome | `--pg-dump`: ferramenta `pg` com comando `dump`, ou ferramenta `pg-dump`? |

Só funcionaria com tudo entre aspas simples, o que tira a vantagem da forma curta. O `!` do Claude é um modo do prompt interativo, não uma convenção de linha de comando.

### 9.2 Outros separadores

| Opção | Por que não |
|---|---|
| `--exec='linha'` | também exige aspas e mistura o comando com as flags do ai-box |
| `+`, `:`, `;` (estilo `find -exec ... ;`) | `;` precisa de escape; ninguém lembra a regra |
| subcomando sem separador (`ai-box run node npm test`) | ambíguo assim que o comando tem flag (`npm test --watch`) |

### 9.3 Claude como espaço endereçável (`ai-box claude -- ...`)

Descartado por falta de uso. O que o repasse permite (`--continue`, `--model`, prompt inicial) já existe dentro da sessão (`/resume`, `/model`, digitar). O único caso exclusivo da linha de comando é o modo sem interação (`ai-box -p "..."`) para automação, sem uso previsto hoje. O repasse implícito atual fica como está, sem custo e sem documentação como recurso; se a automação aparecer, ele já funciona. Com isso, a colisão com o `--tools` do Claude deixa de importar.

## 10. Relação com a análise de taxonomia (mesma data)

| # | Item | Onde entra |
|---|---|---|
| 1 | Proteção de colisões no catálogo | seção 8, fase 1 |
| 2 | Glossário, tabela termo × chave × flag, variáveis não documentadas (`AI_BOX_WEB_PORT`, `AI_BOX_PROJECTS_ROOT`), faixas do catálogo | fase 1 (doc) |
| 3 | `ai-box --tools` agrupado por categoria | fase 1; vira `tool ls` na fase 2 |
| 4 | `--config` → `jail reset` | fase 2, com apelido |
| 5 | `--no-mask`, `--no-import` | substituídos por `mask rm`, `import rm` (fase 2) |
| 6 | chave `mask` → `masks` | fase 2, lendo as duas |
| 6b | `--local-yes`/`--local-no`/`--install-local`/`AI_BOX_INSTALL_OLLAMA` com um nome só | fase 2, com apelidos |
| 6c | `AI_BOX_OLLAMA_URL` → `AI_BOX_LOCAL_URL` | fase 2, lendo as duas |
| 7a | prefixar `ai-memory-server` e `ollama-models` | fase 4 (migração) |
| 7b | `~/.ai-box-token` → `~/.config/ai-box/token` | fase 4 (migração) |
| 8 | scripts 06–09 em subpastas | fase 4 |

Ficam como estão, com a decisão registrada: `allow_sites` sem flag (liberar rede é a ação mais sensível; só pelo toml, com confirmação) e `HOMOLOG_*` sem prefixo (são chaves do `.env` do projeto).

## 11. Questões em aberto

1. O `--` repassado ao Claude hoje quebra `ai-box -- --resume`? (testar abrindo uma sessão)
2. Ações que gravam (`tool add`, `mask add`) abrem a caixa como as flags de hoje, ou só gravam? Proposta: abrem, e `--no-open` só grava.
3. `run <ferramenta>` com a ferramenta fora do `tools`: soma ao toml ou recusa?
4. `on_open` que falha: aborta a sessão ou avisa e segue?
5. Versão do Python do WSL (precisa de 3.11+ para o `tomllib`), ou outro leitor de TOML.
6. `svc`: ciclo de vida (sobe com a sessão e para ao sair, ou fica de pé entre sessões?) e onde ficam os dados.

## 12. Plano de implementação

| Fase | Conteúdo | Quebra algo? |
|---|---|---|
| 0 | Confirmar e, se for o caso, corrigir o repasse do `--` ao Claude | não |
| 1 | Nomes reservados e checagem no `09` (seção 8); doc: glossário, tabela de equivalência, variáveis, faixas do catálogo; `--tools` agrupado | não |
| 2 | Espaços `tool`, `mask`, `import`, `jail` com os verbos; flags atuais como apelidos; `rm`; `masks`; nomes únicos para o Ollama | não (apelidos) |
| 3 | `ai-box run <ferramenta> -- argv`; leitor de TOML; `on_open` e `build` declarativos com confirmação | não |
| 4 | Migrações: prefixo `ai-box-` nos recursos, token em `~/.config/ai-box/`, scripts em subpastas | sim, com migração automática no `setup.sh` |
| futura | `svc` | — |
