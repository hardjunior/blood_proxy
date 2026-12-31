# blood_proxy

Portal guiado, proxy HTTP/1.1 e utilitários de inspeção de tráfego escritos em **[Blood](https://github.com/anomalyco/blood)**, com integração opcional ao **[mitmproxy](https://mitmproxy.org/) / `mitmweb`** para interceptação HTTPS em Windows.

> **Aviso:** Blood está em estágio pré-alpha e este projeto é uma ferramenta de desenvolvimento e depuração local (clean-room HTTP/1.1). O próprio `blood_proxy` responde `501 Not Implemented` para `CONNECT` (HTTPS MITM) por design — para inspecionar tráfego HTTPS/TLS, utilize o `mitmweb` integrado pelo portal.

## Recursos

- **Portal web guiado (`http://127.0.0.1:8080/`):** abre automaticamente ao iniciar `blood_proxy.exe`, com checklist passo a passo validado em tempo real (`/api/status`).
- **Proxy HTTP/1.1 local:** encaminhamento com reescrita de absolute-form para origin-form, remoção de `Proxy-Connection` e histórico em memória.
- **Filtros combinados automáticos:** filtre por domínio/host, método, faixa de status (`2xx`, `3xx`, `4xx`, `5xx` ou código exato) e substring de URL/caminho. O portal também gera automaticamente a expressão de filtro equivalente para o `mitmweb` (ex.: `~d example.com ~m GET ~c 300-399 ~u /api`).
- **Exportação do histórico:** endpoints locais `/history` (texto) e `/history.json` (JSON estruturado com request/response completos).
- **Lançador de aplicativos (`.exe`) e navegador isolado:** inicia qualquer executável `.exe` com `HTTP_PROXY`, `HTTPS_PROXY`, `ALL_PROXY`, `SSL_CERT_FILE`, `REQUESTS_CA_BUNDLE` e `NODE_EXTRA_CA_CERTS` configurados apenas para o processo filho (e com perfil isolado + `--proxy-server` para navegadores Chromium).
- **Repeater e Decoder:** reenvio de requisições HTTP/1.1 salvas em arquivo (com override opcional de `host:port`) e codec Base64 / Hex / URL na CLI e no portal web.
- **Segurança local:** servidor vinculado apenas a `127.0.0.1`, renderização de tráfego com `textContent` (sem XSS no portal), validação de caminhos `.exe` e execução de scripts por lista explícita de argumentos.

## Pré-requisitos

### Para rodar testes / checagem (sem LLVM)
- **[Blood](https://github.com/anomalyco/blood)** (`blood 0.0.28` ou compatível)

### Para gerar `blood_proxy.exe` no Windows
- **LLVM / Clang 16+** (`clang.exe`, `lld-link.exe`)
- **MSVC CRT + Windows SDK (`x86_64`)** (via Visual Studio Build Tools ou `xwin`)
- Variáveis opcionais caso os binários não estejam no `PATH`: `BLOOD_CC`, `LIB`, `INCLUDE`

### Para inspeção HTTPS com `mitmweb` (opcional)
- Python + `mitmproxy`:
  ```powershell
  pip install mitmproxy
  ```
- O `blood_proxy` procura `mitmweb.exe` nesta ordem:
  1. Variável de ambiente `MITMWEB_PATH`
  2. `%LOCALAPPDATA%\blood-proxy\mitmproxy-venv\Scripts\mitmweb.exe`
  3. `PATH` do sistema (`where.exe mitmweb.exe`)

## Compilar e testar

```powershell
# Checagem estática, testes na VM e lint
blood check
blood test --engine vm
blood lint

# Gerar executável nativo no Windows
blood build -o blood_proxy.exe
```

## Uso rápido

### 1. Abrir o Portal Guiado
```powershell
.\blood_proxy.exe
```
Sobe o proxy/portal em `http://127.0.0.1:8080/` e abre automaticamente no navegador (use `blood_proxy.exe proxy 8080 --no-open` para não abrir aba).

### 2. Testar uma requisição HTTP pelo proxy
```powershell
curl.exe -i --proxy http://127.0.0.1:8080 http://example.com/
curl.exe "http://127.0.0.1:8080/history"
curl.exe "http://127.0.0.1:8080/history.json?host=example.com&method=GET"
```

### 3. Analisar um navegador ou aplicativo (`.exe`)
Pelo portal (seção *3. Analisar navegador ou aplicativo*) ou diretamente pela CLI:
```powershell
# Inicia um aplicativo .exe usando o proxy (porta padrão: 8082 do mitmweb)
.\blood_proxy.exe app "C:\caminho\para\meu-app.exe" 8082

# Chrome isolado apontando para o proxy
.\start-chrome-proxy.ps1 -Url "http://mitm.it" -ProxyPort 8082
```

> **Limitação técnica:** aplicativos que ignoram variáveis de ambiente de proxy (sockets nativos diretos) ou aplicam *certificate pinning* não passam automaticamente pelo proxy. Para esses casos, o `mitmproxy` oferece `--mode local:<nome.exe>` (requer privilégio de Administrador/WinDivert no Windows).

### 4. Certificado CA para HTTPS (`mitmweb`)
1. Inicie o `mitmweb` pelo portal (ou com `.\start-mitmweb.ps1`).
2. No navegador isolado, acesse `http://mitm.it` e baixe o certificado para Windows (`mitmproxy-ca-cert.cer`).
3. Instale em **Usuário Atual → Autoridades de Certificação Raiz Confiáveis** apenas durante a análise.
4. Ao finalizar, remova o certificado em `certmgr.msc` se não for mais utilizá-lo.

### 5. Outros comandos CLI
```powershell
.\blood_proxy.exe repeater minha-requisicao.http [host:port]
.\blood_proxy.exe inspect minha-requisicao.http
.\blood_proxy.exe decode base64-enc "hello blood"
.\blood_proxy.exe decode base64-dec "aGVsbG8gYmxvb2Q="
.\blood_proxy.exe decode hex-enc "GET /"
.\blood_proxy.exe decode url-enc "a=1&b=hello world"
.\blood_proxy.exe help
```

## Estrutura do projeto

| Arquivo | Descrição |
|---|---|
| `package.blood` | Manifesto do pacote Blood |
| `main.blood` | CLI (`proxy`, `app`, `repeater`, `decode`, `inspect`, `help`) |
| `proxy.blood` | Servidor proxy HTTP/1.1, roteamento de APIs e encaminhamento |
| `portal.blood` | Portal web guiado, validação `/api/status` e integração segura com scripts |
| `http_msg.blood` | Parser/serializador HTTP/1.1 e reescrita para origin-form |
| `history.blood` | Histórico em memória, filtros combinados, gerador de filtro `mitmweb` e JSON |
| `decoder.blood` | Utilitários Base64, Hex e URL encode/decode |
| `start-mitmweb.ps1` | Inicializador do `mitmweb` com suporte a `-ViewFilter` |
| `start-chrome-proxy.ps1` | Inicializador do Chrome com perfil temporário isolado |
| `launch-app-proxy.ps1` | Inicializador de `.exe` com variáveis de proxy e CA |
| `portal-actions.ps1` | Despachante seguro chamado pelo portal web |

## Variáveis de ambiente opcionais

- `MITMWEB_PATH`: caminho explícito para `mitmweb.exe`.
- `BLOOD_PROXY_PROFILE_DIR`: diretório base para perfis isolados de navegadores Chromium (padrão: `%TEMP%`).

## Licença

MIT
