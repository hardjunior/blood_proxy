<div align="center">

<img src="assets/banner.png" alt="blood_proxy banner" width="100%" />

<p><strong>Proxy HTTP/1.1, portal guiado e orquestração <code>mitmweb</code> escritos em Blood.</strong></p>

<p>
  <a href="https://github.com/anomalyco/blood"><img alt="Language: Blood" src="https://img.shields.io/badge/Blood-0.0.28-ff6b6b?style=flat-square&labelColor=151924" /></a>
  <img alt="Platform: Windows x64" src="https://img.shields.io/badge/Windows-x64-79b8ff?style=flat-square&labelColor=151924" />
  <img alt="Protocol: HTTP/1.1" src="https://img.shields.io/badge/HTTP%2F1.1-clean--room-56d364?style=flat-square&labelColor=151924" />
  <a href="https://mitmproxy.org/"><img alt="HTTPS via mitmweb" src="https://img.shields.io/badge/HTTPS-mitmweb-9aa3b2?style=flat-square&labelColor=151924" /></a>
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-e3b341?style=flat-square&labelColor=151924" /></a>
</p>

<p>
  <a href="#capacidades">Capacidades</a> &middot;
  <a href="#arquitetura">Arquitetura</a> &middot;
  <a href="#inicio-rapido">Início rápido</a> &middot;
  <a href="#https-e-aplicativos">HTTPS e apps</a> &middot;
  <a href="#cli">CLI</a> &middot;
  <a href="#documentacao">Docs &amp; Spec</a> &middot;
  <a href="#estrutura">Estrutura</a> &middot;
  <a href="#seguranca">Segurança</a>
</p>

</div>

---

O **`blood_proxy`** é uma ferramenta local de depuração de tráfego HTTP/1.1 compilada para um executável nativo leve em **[Blood](https://github.com/anomalyco/blood)**. Ao executar o `.exe`, ele sobe um portal web em `127.0.0.1:8080` com checklist validado em tempo real, construtor automático de filtros, histórico em texto/JSON, *Repeater*, *Decoder* e integração direta com **[mitmproxy](https://mitmproxy.org/) / `mitmweb`** para análise HTTPS.

> [!NOTE]
> Blood está em estágio pré-alpha (`0.x`). Por design, o `blood_proxy` responde **`501 Not Implemented`** para túneis `CONNECT` (TLS MITM) — para descriptografar HTTPS em testes autorizados, o portal orquestra o **`mitmweb`**.

<a id="capacidades"></a>
## Capacidades

| Recurso | O que faz |
| :--- | :--- |
| **Portal em abas** | Workbench em `http://127.0.0.1:8080/` com abas (`Início`, `Tráfego`, `Repeater`, `Coleções`, `Comparer`, `Decoder`, `Apps & Extensão`), *auto-refresh* `2s`, **Headers / Body (Pretty JSON) / Raw**, limpar/remover itens e checagem real de confiança do certificado CA no Windows. |
| **Ingest HTTPS unificado** | Addon `mitm_ingest.py` envia fluxos HTTPS do `mitmweb` automaticamente para `POST /api/ingest` no mesmo portal, filtro, Diff e Repeater. |
| **Persistência automática** | Histórico JSONL e coleções JSON salvos por padrão em `%LOCALAPPDATA%\blood-proxy\` (use `--no-persist` para modo volátil). |
| **Extensão opcional (`extension/`)** | Extensão Manifest V3 para Chrome/Edge com status ao vivo, filtro por aba ativa, envio manual ao histórico e Decoder rápido. |
| **Proxy HTTP/1.1** | Encaminha requisições com reescrita de *absolute-form* para *origin-form*, remove `Proxy-Connection` e força `Connection: close`. |
| **Filtro automático** | Filtra por host, método, status (`2xx`/`3xx`/`4xx`/`5xx`/código) e substring de URL — e gera a expressão equivalente para `mitmweb` (ex.: `~d example.com ~m GET ~c 300-399 ~u /api`). |
| **Histórico & exportação** | Visualizador no portal com Request/Response completos, além de `/history` (texto) e `/history.json` (JSON estruturado). |
| **Launcher de `.exe`** | Inicia qualquer aplicativo `.exe` com variáveis de proxy e CA configuradas apenas no processo filho (e perfil isolado para navegadores Chromium). |
| **Repeater & Coleções** | Botão "Repeater" nas linhas do histórico, edição/reenvio direto no portal (`POST /api/repeater/send`) e coleções salvas em JSON (`--collections-file`). |
| **Comparer (Diff) & `curl`** | Diff LCS visual entre duas respostas (`Diff A` / `Diff B`), exportação `curl.exe` e persistência opcional do histórico em JSONL (`--history-file`). |
| **Decoder** | Converte Base64, Hex e URL no portal ou CLI. |

<a id="arquitetura"></a>
## Arquitetura

```mermaid
flowchart LR
    C["Browser / App (.exe)"] --> P["blood_proxy.exe (127.0.0.1:8080)"]
    C -. "HTTPS / TLS" .-> M["mitmweb (127.0.0.1:8082)"]
    P --> U["Servidor HTTP/1.1"]
    M --> U
    P --> UI["Portal Web + /api/status + /history.json"]
    M --> MW["UI mitmweb (127.0.0.1:8081)"]
```

<a id="inicio-rapido"></a>
## Início rápido

### 1. Compilar e testar

```powershell
# Pipeline completo (inclui PSScriptAnalyzer, integração E2E e ZIP de release)
.\orchestrator.ps1 -Stage full

# Pipeline rápido
.\orchestrator.ps1

# Ou individualmente (check/test não exigem LLVM)
blood check
blood test --engine vm
blood lint
blood build -o blood_proxy.exe
```

### 2. Abrir o portal

```powershell
.\blood_proxy.exe
```

O navegador abre automaticamente em **`http://127.0.0.1:8080/`**. Use `--no-open` para subir sem abrir aba (`.\blood_proxy.exe proxy 8080 --no-open`).

### 3. Capturar e filtrar tráfego HTTP

```powershell
curl.exe -i --proxy http://127.0.0.1:8080 http://example.com/
curl.exe "http://127.0.0.1:8080/history"
curl.exe "http://127.0.0.1:8080/history.json?host=example.com&method=GET"
```

<a id="https-e-aplicativos"></a>
## HTTPS (`mitmweb`) e aplicativos `.exe`

Pelo próprio portal, você pode iniciar o **`mitmweb`** já com o filtro configurado, abrir um **Chrome isolado** ou apontar para um **`.exe`** específico. Pela CLI:

```powershell
# Inicia um aplicativo .exe passando pelo proxy (padrão: porta 8082 do mitmweb)
.\blood_proxy.exe app "C:\caminho\para\meu-app.exe" 8082

# Chrome isolado sem alterar seu perfil principal nem o proxy do Windows
.\start-chrome-proxy.ps1 -Url "http://mitm.it" -ProxyPort 8082
```

As variáveis injetadas apenas no processo filho são: `HTTP_PROXY`, `HTTPS_PROXY`, `ALL_PROXY`, `SSL_CERT_FILE`, `REQUESTS_CA_BUNDLE` e `NODE_EXTRA_CA_CERTS`.

<details>
<summary><strong>Configurar e remover o certificado CA para HTTPS</strong></summary>

1. Inicie o `mitmweb` pelo portal ou com `.\start-mitmweb.ps1`.
2. Abra `http://mitm.it` no navegador isolado e baixe `mitmproxy-ca-cert.cer` (Windows).
3. Instale em **Usuário Atual → Autoridades de Certificação Raiz Confiáveis** apenas durante a análise.
4. Ao finalizar, remova o certificado `mitmproxy` em `certmgr.msc`.

</details>

<details>
<summary><strong>Pré-requisitos e detecção de ferramentas</strong></summary>

- **Testes sem compilador nativo:** [Blood](https://github.com/anomalyco/blood) (`0.0.28` ou compatível).
- **Build `.exe` no Windows:** LLVM/Clang 16+ (`clang.exe`, `lld-link.exe`) e MSVC CRT + Windows SDK `x86_64` (Visual Studio Build Tools ou `xwin`). Variáveis opcionais: `BLOOD_CC`, `LIB`, `INCLUDE`.
- **Inspeção HTTPS (opcional):** `pip install mitmproxy`. O portal detecta `mitmweb.exe` nesta ordem:
  1. Variável `MITMWEB_PATH`
  2. `%LOCALAPPDATA%\blood-proxy\mitmproxy-venv\Scripts\mitmweb.exe`
  3. `PATH` do sistema (`where.exe mitmweb.exe`)
- **Perfis isolados:** `%TEMP%` (personalizável via `BLOOD_PROXY_PROFILE_DIR`).

</details>

<a id="cli"></a>
## Referência da CLI

| Comando | Descrição |
| :--- | :--- |
| `blood_proxy` | Sobe o portal em `http://127.0.0.1:8080/` e abre no navegador. |
| `blood_proxy proxy [porta] [--no-open] [--no-persist] [--timeout-ms N] [--workers N] [--history-file PATH] [--collections-file PATH]` | Inicia o proxy/portal concorrente (persistência em `%LOCALAPPDATA%\blood-proxy\` por padrão). |
| `blood_proxy app <app.exe> [porta] [args]` | Inicia um `.exe` configurado para usar o proxy. |
| `blood_proxy repeater <arquivo> [host:port] [--timeout-ms N]` | Reenvia uma requisição HTTP/1.1 salva. |
| `blood_proxy curl <arquivo>` | Converte uma requisição HTTP/1.1 salva em comando `curl.exe`. |
| `blood_proxy inspect <arquivo>` | Faz o parse e exibe headers e versão reescrita. |
| `blood_proxy decode <op> <texto>` | `base64-enc`, `base64-dec`, `hex-enc`, `hex-dec`, `url-enc`, `url-dec`. |
| `blood_proxy help` | Exibe a ajuda rápida. |

<a id="documentacao"></a>
## Documentação, especificação e evolução

| Documento | Conteúdo |
| :--- | :--- |
| **[`orchestrator.ps1`](orchestrator.ps1)** | Orquestrador do ciclo de vida (`status`, `audit`, `scripts`, `analyze`, `check`, `test`, `lint`, `build`, `smoke`, `integration`, `package`, `pipeline`, `full`). |
| **[`tests/integration.ps1`](tests/integration.ps1)** | Suíte de integração ponta a ponta com servidor HTTP mock determinístico (18 asserções). |
| **[`package-release.ps1`](package-release.ps1)** | Gera `dist/blood_proxy-<versão>-windows-x86_64.zip` e `SHA256SUMS.txt`. |
| **[`.github/workflows/ci.yml`](.github/workflows/ci.yml)** | CI no GitHub Actions (`blood check`/`test`/`lint` + auditoria PowerShell/PSScriptAnalyzer). |
| **[`docs/architecture.md`](docs/architecture.md)** | Arquitetura de módulos, decisões de design e fluxo de requisições. |
| **[`docs/development.md`](docs/development.md)** | Guia de desenvolvimento, variáveis de ambiente e convenções Blood. |
| **[`specs/SPEC.md`](specs/SPEC.md)** | Especificação funcional/não funcional, contratos `/api/*`, schema JSON e invariantes. |
| **[`specs/ROADMAP.md`](specs/ROADMAP.md)** | Plano de evolução em fases. |

<a id="estrutura"></a>
## Estrutura do projeto

| Arquivo | Responsabilidade |
| :--- | :--- |
| `package.blood` | Manifesto do pacote Blood |
| `main.blood` | Ponto de entrada e parsing dos comandos CLI |
| `proxy.blood` | Servidor proxy HTTP/1.1, rotas `/api/*` e encaminhamento |
| `portal.blood` | HTML do portal guiado, `/api/status` e chamada segura dos scripts |
| `http_msg.blood` | Parser/serializador HTTP/1.1 e reescrita para *origin-form* |
| `history.blood` | Histórico em memória, filtros combinados, gerador `mitmweb` e JSON |
| `decoder.blood` | Codecs Base64, Hex e URL |
| `workbench.blood` | Exportação `curl`, Comparer (diff LCS), coleções JSON e persistência JSONL |
| `portal-actions.ps1` | Despachante chamado pelo portal via argumentos explícitos |
| `start-mitmweb.ps1` | Inicializador do `mitmweb` com suporte a `-ViewFilter` |
| `start-chrome-proxy.ps1` | Inicializador do Chrome em perfil temporário isolado |
| `launch-app-proxy.ps1` | Inicializador de `.exe` com variáveis de proxy e CA |
| `orchestrator.ps1` | Pipeline unificado de auditoria, checagem, build e smoke test |
| `docs/` | Arquitetura e guia de desenvolvimento |
| `specs/` | Especificação técnica (`SPEC.md`) e roadmap (`ROADMAP.md`) |
| `mitm_ingest.py` | Addon `mitmproxy` que encaminha fluxos HTTPS para `POST /api/ingest` |
| `extension/` | Extensão opcional Manifest V3 para Chrome/Edge (`blood_proxy Companion`) |
| `assets/banner.png` | Banner do repositório |

<a id="seguranca"></a>
## Segurança e limitações

> [!WARNING]
> Use apenas em ambientes, aplicativos e domínios que você tem autorização para analisar.

- **Escopo de rede:** o portal e o proxy escutam exclusivamente em `127.0.0.1` (não ficam expostos na rede local).
- **Prevenção de XSS e injeção:** o portal renderiza dados capturados com `textContent`, valida a extensão `.exe` e executa scripts com arrays explícitos de argumentos (sem concatenação em shell).
- **Limitação de interceptação:** aplicativos que ignoram variáveis de ambiente de proxy (sockets diretos) ou usam *certificate pinning* não passam automaticamente pelo proxy. Para esses casos, o `mitmproxy` oferece `--mode local:<nome.exe>` (requer Administrador/WinDivert no Windows).

## Licença

Distribuído sob a licença **[MIT](LICENSE)**.
