# Especificação Técnica — `blood_proxy`

- **Versão do spec:** `1.4` (Unified Ingest + Tabbed Workbench + Extension)
- **Escopo:** proxy HTTP/1.1 local, portal web guiado, filtros combinados, `repeater`, `decoder` e orquestração opcional de `mitmweb` no Windows.

## 1. Requisitos funcionais

### RF-01 — Proxy HTTP/1.1
- Escuta exclusivamente em `127.0.0.1:<porta>` (padrão `8080`).
- Aceita requisições em *absolute-form* (`GET http://host:port/path HTTP/1.1`) e *origin-form* (`GET /path HTTP/1.1` com header `Host`).
- Reescreve requisições encaminhadas para *origin-form*, remove `Proxy-Connection`, garante header `Host` e define `Connection: close`.
- Suporta hosts IPv4, nomes DNS e literais IPv6 (`[::1]:8080`).
- Requisições `CONNECT` devem ser registradas no histórico e responder **`501 Not Implemented`**.
- Respostas com `Transfer-Encoding: chunked` são decodificadas automaticamente para corpo completo com `Content-Length` reescrito (suporta extensões de chunk e trailers).
- Payloads binários (não-UTF-8) são encaminhados byte a byte sem corrupção; o histórico armazena prévia UTF-8 *lossy* e os flags `is_binary` e `decoded_chunked`.
- Conexões upstream aplicam timeout configurável (`--timeout-ms`, padrão `10000` ms; `0` desativa).
- O servidor atende múltiplos clientes concorrentemente com pool de workers (`std.tasks` + `std.sync.Channel` + `std.sync.Mutex<History>`, `--workers`, padrão `4`, faixa `1..64`).
- Erros de sintaxe/UTF-8 devem responder **`400 Bad Request`**; falhas de DNS/conexão/timeout upstream devem responder **`502 Bad Gateway`**.

### RF-02 — Detecção de auto-requisição e portal web
- Requisições `GET` cujo destino seja `127.0.0.1:<porta>`, `localhost:<porta>`, `[::1]:<porta>` ou `blood.proxy` não devem ser encaminhadas para upstream.
- `GET /` retorna o portal HTML guiado (`text/html; charset=utf-8`, status `200`).
- Ao iniciar sem argumentos (`blood_proxy.exe`) ou com `proxy [porta]` sem `--no-open`, o sistema tenta abrir `http://127.0.0.1:<porta>/` no navegador padrão.

### RF-03 — Contratos de API local

| Endpoint | Resposta | Campos / Comportamento |
| :--- | :--- | :--- |
| `GET /api/status` | `200 application/json` | `{ blood_proxy_port, mitm_proxy_port, mitm_web_port, mitmweb_installed, ca_cert_generated, ca_cert_trusted, chrome_installed, captured_count, mitm_script_ready, upstream_timeout_ms, workers, history_persistent, collections_persistent }` |
| `POST /api/ingest` | `200 application/json` | JSON `IngestPayload`. Recebe fluxos HTTP/HTTPS do addon `mitm_ingest.py` ou da extensão opcional `extension/`. |
| `POST /api/history/clear` | `200 application/json` | Limpa o histórico em memória e atualiza o JSONL. |
| `POST /api/history/delete` | `200 application/json` | JSON: `{ id }`. Remove uma entrada do histórico e atualiza o JSONL. |
| `GET /api/curl` | `200 application/json` | Query: `id`. Exporta a requisição `#id` como comando `curl.exe`. Retorna `{ ok, command, message }`. |
| `GET /api/diff` | `200 application/json` | Query: `left`, `right`. Diff LCS linha a linha das respostas. Retorna `{ ok, message, left_id, right_id, same_count, add_count, del_count, lines }`. |
| `POST /api/repeater/send` | `200 application/json` | JSON: `{ host, port, timeout_ms, raw_request }`. Encaminha ao upstream, registra no histórico e retorna `{ ok, error, history_id, status, is_binary, decoded_chunked, req_bytes, resp_bytes, raw_response }`. |
| `GET /api/collections` | `200 application/json` | Retorna array JSON de `SavedRequest`. |
| `POST /api/collections/save` | `200 application/json` | JSON: `{ name, host, port, raw_request }`. Salva em memória e em disco (`--collections-file`). |
| `POST /api/collections/delete` | `200 application/json` | JSON: `{ id }`. Remove a requisição salva e atualiza o arquivo. |
| `GET /api/start-mitmweb` | `200 application/json` | Query: `filter` ou `host`, `method`, `status`, `q`. Inicia `start-mitmweb.ps1` com filtro aplicado. Retorna `{ ok, message }`. |
| `GET /api/open-chrome` | `200 application/json` | Query: `url`, `port`. Abre Chrome isolado apontando para `127.0.0.1:<port>`. Retorna `{ ok, message }`. |
| `GET /api/launch-app` | `200 application/json` | Query: `exe`, `port`, `args`. Valida extensão `.exe` e existência antes de executar. Retorna `{ ok, message }`. |
| `GET /history` | `200 text/plain` | Aceita `host`, `method`, `status`, `q`. Retorna linhas `#id status METHOD http://host:port/path (req=NB resp=NB)`. |
| `GET /history.json` | `200 application/json` | Aceita `host`, `method`, `status`, `q`. Retorna array JSON de `TrafficEntry`. |

### RF-04 — Filtro combinado e tradução para `mitmweb`

| Campo query | Regra no `blood_proxy` | Tradução `mitmweb` |
| :--- | :--- | :--- |
| `host` | substring case-insensitive em `entry.host` | `~d <host>` |
| `method` | igualdade exata case-insensitive | `~m <METHOD>` |
| `status` | `2xx`, `3xx`, `4xx`, `5xx` ou código numérico | `~c 200-299` ... `~c 500-599` ou `~c <code>` |
| `q` | substring case-insensitive em `host + target` | `~u <q>` |

### RF-05 — Schema `TrafficEntry` (JSON)

```json
{
  "id": 1,
  "method": "GET",
  "host": "example.com",
  "port": 80,
  "target": "/",
  "status": 200,
  "req_bytes": 120,
  "resp_bytes": 540,
  "is_binary": false,
  "decoded_chunked": false,
  "raw_request": "GET http://example.com/ HTTP/1.1\r\n...",
  "raw_response": "HTTP/1.1 200 OK\r\n..."
}
```

### RF-06 — CLI

| Comando | Contrato |
| :--- | :--- |
| `blood_proxy` | Equivalente a `blood_proxy proxy 8080`. |
| `blood_proxy proxy [porta] [--no-open] [--timeout-ms N] [--workers N] [--history-file PATH] [--collections-file PATH]` | `porta` em `1..65535`; `workers` em `1..64`; persistência atômica opcional; código `2` em argumento inválido. |
| `blood_proxy app <app.exe> [porta] [args]` | Exige extensão `.exe` e arquivo existente; código `2` em validação, `1` em falha de execução. |
| `blood_proxy repeater <arquivo> [host:port] [--timeout-ms N]` | Lê arquivo HTTP/1.1 (binário-safe), aplica override opcional de destino e imprime resposta upstream. |
| `blood_proxy curl <arquivo>` | Converte um arquivo HTTP/1.1 salvo em comando `curl.exe`. |
| `blood_proxy inspect <arquivo>` | Imprime metadados, headers, `Content-Length` (se existir) e forma reescrita. |
| `blood_proxy decode <op> <texto>` | `base64-enc`, `base64-dec`, `hex-enc`, `hex-dec`, `url-enc`, `url-dec`. |
| `blood_proxy help` | Exibe ajuda e retorna código `0`. |

## 2. Requisitos não funcionais e invariantes de segurança

- **RNF-01 (Isolamento de rede):** nenhum listener pode fazer bind em `0.0.0.0`.
- **RNF-02 (Zero XSS no portal):** todo conteúdo vindo de tráfego HTTP ou query strings deve ser inserido via DOM `textContent` / `.value`, nunca `innerHTML`.
- **RNF-03 (Sem shell injection):** processos filhos devem ser lançados com `std.sys.Command` (`program` + `args[]`) e scripts PowerShell com parâmetros tipados.
- **RNF-04 (Portabilidade):** nenhum caminho pessoal ou domínio privado pode existir em arquivos versionados.
- **RNF-05 (Qualidade):** toda mudança deve passar em `orchestrator.ps1 -Stage full` (`audit`, `scripts`, `analyze`, `check`, `test`, `lint`, `build`, `smoke`, `integration`, `package`) e no workflow `.github/workflows/ci.yml`.

## 3. Fora de escopo (v1.0)

- Descriptografia TLS/HTTPS nativa em Blood (`CONNECT` permanece `501` e delegado ao `mitmweb`).
- Suporte nativo a HTTP/2, HTTP/3, WebSockets ou *certificate pinning bypass*.
- Interceptação automática de processos que ignoram variáveis de proxy sem WinDivert/Administrador.
