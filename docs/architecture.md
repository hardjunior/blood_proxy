# Arquitetura — `blood_proxy`

Este documento descreve os componentes internos do `blood_proxy`, o fluxo de dados e as fronteiras de segurança adotadas.

## Visão geral

O projeto separa intencionalmente o **núcleo HTTP/1.1 em Blood** da **orquestração HTTPS via `mitmweb`**:

```mermaid
flowchart TD
    subgraph Client["Cliente local"]
        BR["Navegador (Chrome isolado)"]
        APP["Aplicativo (.exe)"]
        CLI["curl / scripts CLI"]
    end

    subgraph Core["blood_proxy.exe (Blood)"]
        MAIN["main.blood (CLI & entrypoint)"]
        SRV["proxy.blood (TCP listener & router)"]
        HTTP["http_msg.blood (Parser / Serializer)"]
        HIST["history.blood (Store & Filters)"]
        DEC["decoder.blood (Base64 / Hex / URL)"]
        PRT["portal.blood (HTML UI & /api/*)"]
    end

    subgraph Helpers["Scripts PowerShell"]
        ACT["portal-actions.ps1"]
        SM["start-mitmweb.ps1"]
        SC["start-chrome-proxy.ps1"]
        LA["launch-app-proxy.ps1"]
    end

    subgraph External["Processos externos"]
        MW["mitmweb (127.0.0.1:8082 / UI 8081)"]
        UP["Servidor HTTP/HTTPS remoto"]
    end

    CLI --> MAIN
    BR --> SRV
    APP --> MW
    BR -. "HTTPS" .-> MW
    SRV --> HTTP
    SRV --> HIST
    SRV --> PRT
    MAIN --> DEC
    PRT --> ACT
    ACT --> SM
    ACT --> SC
    ACT --> LA
    SM --> MW
    SRV --> UP
    MW --> UP
```

## Módulos Blood

| Módulo | Tipo | Responsabilidade |
| :--- | :--- | :--- |
| `main.blood` | CLI / Entrypoint | Despacha `proxy`, `app`, `repeater`, `inspect`, `decode` e `help`. |
| `proxy.blood` | Rede / Roteamento | Escuta em `127.0.0.1:<porta>`, detecta auto-requisições, atende `/api/*`, `/history*` e encaminha HTTP/1.1. |
| `portal.blood` | UI / Integração | Serve o HTML do portal guiado, coleta status real (`/api/status`) e invoca `portal-actions.ps1` com `argv` explícito. |
| `http_msg.blood` | Domínio puro | Parsing/serialização HTTP/1.1, split host/porta (IPv4/IPv6), reescrita para *origin-form*. |
| `history.blood` | Domínio puro | Armazenamento em memória, `TrafficFilter`, exportação JSON (`@derive(std.Json)`) e gerador de filtro `mitmweb`. |
| `decoder.blood` | Domínio puro | Codecs Base64, Hex e URL sobre `std.enc` e `std.url`. |
| `workbench.blood` | Domínio + persistência | Exportação `curl`, diff LCS (`Comparer`), coleções salvas do Repeater (JSON) e persistência JSONL atômica do histórico. |

## Decisões de design

1. **Separação puro vs. I/O via efeitos Blood (`needs`):** parsing, filtros, histórico e codecs não usam `Net`, `Fs` nem `Process`, permitindo validação rápida e determinística em `blood test --engine vm`.
2. **Sem auto-loop:** requisições com `Host` igual a `127.0.0.1:<porta>`, `localhost:<porta>`, `[::1]:<porta>` ou `blood.proxy` são tratadas pelo portal em vez de encaminhadas ao upstream.
3. **Sem HTTPS MITM nativo no Blood:** `CONNECT` responde `501 Not Implemented` porque a pilha TLS do Blood ainda não é auditada; a descriptografia TLS é delegada ao `mitmweb`.
4. **Injeção de proxy sem alterar o SO:** `launch-app-proxy.ps1` configura variáveis de ambiente (`HTTP_PROXY`, `HTTPS_PROXY`, `ALL_PROXY`, `SSL_CERT_FILE`, `REQUESTS_CA_BUNDLE`, `NODE_EXTRA_CA_CERTS`) apenas para o processo filho.
5. **Prevenção de XSS e command injection:** o portal monta a tabela e os detalhes exclusivamente com `textContent`; o backend valida caminhos `.exe` e executa processos por array de argumentos (`std.sys.Command`), nunca por concatenação em shell.

## Fluxo de requisições

1. `handle_client` lê a requisição como bytes brutos (`read_http_bytes`), preservando payloads binários e detectando `Content-Length` ou `Transfer-Encoding: chunked`.
2. `parse_request_bytes` normaliza `host`, `port` e `origin_path` (aceitando *absolute-form* e *origin-form*) mantendo o corpo bruto em `Vec<u8>`.
3. Se `method == "GET"` e `is_dashboard_request` for verdadeiro, responde localmente com portal HTML, `/api/status`, `/api/*`, `/history` ou `/history.json` (lendo o `History` protegido por `std.sync.Mutex`).
4. Se `method == "CONNECT"`, registra a tentativa no histórico e responde `501 Not Implemented`.
5. Caso contrário, `forward_request_bytes` resolve o destino via IP literal ou `std.sys.Dns`, conecta com `timeout_to_timespec(upstream_timeout_ms)`, envia os bytes reescritos com `Connection: close`, decodifica respostas `chunked` se necessário, registra prévia UTF-8 *lossy* + flags (`is_binary`, `decoded_chunked`) e devolve os bytes exatos ao cliente.
6. `serve_proxy` distribui conexões aceitas para um pool de workers (`std.tasks.PoolTasks` + `std.sync.Channel<std.os.Fd>`), permitindo atendimento concorrente de múltiplos clientes.
