# Lanedeck

[English](#english)

Uma raia na barra de menus para cada branch em andamento: agente, worktree, servidor local, estado do Git, pull request e checks em uma linha.

<p>
<img src="docs/images/repositorios.png" width="270" alt="Aba Repositórios, com as branches em andamento de cada repositório">
<img src="docs/images/agentes.png" width="270" alt="Aba Agentes, com a sessão que espera resposta primeiro">
<img src="docs/images/servidores.png" width="270" alt="Aba Servidores, com porta, CPU e memória">
</p>

- **Repositórios:** encontrados sozinhos na pasta pessoal. O que precisa de você fica num bloco no topo, e cada branch mostra um só estado. Você escolhe o período e o que aparece em cada linha.
- **Agentes:** sessões abertas do Claude Code, Codex, Cursor, OpenCode e Gemini, com tokens e custo estimado para o Claude Code. Um botão abre o app onde o agente está rodando.
- **Servidores:** servidores locais abertos, os dos seus projetos separados dos outros, com porta, branch, CPU e memória.

## Baixar

[Baixe a versão mais recente](https://github.com/felipeselau/lanedeck/releases/latest). É grátis, para macOS 14 ou mais novo em Macs com chip Apple.

O app não é notarizado pela Apple, então o macOS bloqueia a primeira abertura. Para liberar, abra o app uma vez, vá em Ajustes do Sistema > Privacidade e Segurança e clique em Abrir Mesmo Assim. Os passos completos estão em [`docs/INSTALL.md`](docs/INSTALL.md).

## O que ele lê no Mac

- Os repositórios Git da pasta pessoal, sem `fetch`. Mesa, Documentos, Downloads e iCloud Drive só entram se você incluir.
- Os processos do seu usuário: pasta, comando, portas abertas, CPU e memória.
- Pull requests e checks, pelo `gh` em que você já entrou. O app não lê nem guarda o token.
- As sessões do Claude Code, por `claude agents --json`. Dos arquivos de sessão em `~/.claude/projects`, só identificadores, modelo e contagem de tokens, nunca o texto das conversas.

Não há telemetria, e o app não pede a permissão de Acessibilidade.

## O que ele acessa na internet

- O GitHub, pelo `gh`, para pull requests e checks das suas branches.
- A lista pública de versões deste repositório, no máximo uma vez por dia, para avisar quando há versão nova. O pedido não leva nada sobre você ou seus repositórios, e o app não baixa nem instala nada. Dá para desligar nos Ajustes.
- "Enviar opinião" abre uma issue pública no navegador, só com as versões do app e do macOS preenchidas. Nada é enviado até você confirmar lá.

As notificações vêm desligadas. Quando ligadas, mostram a branch e o repositório, nunca a conversa com o agente.

## O que ele altera

Só duas coisas, sempre depois de confirmação: parar um servidor e remover a pasta de uma branch integrada.

> **Atenção:** "Remover pasta" apaga a pasta da worktree com `git worktree remove`. Os arquivos ignorados pelo Git que estão nela, como `.env` e `node_modules`, são apagados **sem passar pelo Lixo**. O app lista esses arquivos antes de confirmar. A branch continua no repositório.

## Desenvolvimento

```bash
scripts/bundle.sh
scripts/test.sh
```

As regras de segurança estão em [`CLAUDE.md`](CLAUDE.md), os módulos em [`docs/CONTRACT.md`](docs/CONTRACT.md) e o lançamento em [`docs/RELEASING.md`](docs/RELEASING.md).

## Licença

© 2026 Luiz Felipe Scheffer Selau. **Todos os direitos reservados.** O código está público apenas para consulta; não há licença para copiar, modificar, distribuir ou usar comercialmente sem autorização por escrito. Veja [`LICENSE`](LICENSE).

---

## English

One lane in the menu bar for each branch in progress: agent, worktree, local server, Git state, pull request and checks in one line.

<p>
<img src="docs/images/repositories.png" width="270" alt="Repositories tab, with the branches in progress in each repository">
<img src="docs/images/agents.png" width="270" alt="Agents tab, with the session that waits for an answer first">
<img src="docs/images/servers.png" width="270" alt="Servers tab, with port, CPU and memory">
</p>

- **Repositories:** found in your home folder without setup. What needs you is in a block on top, and each branch shows a single state. You choose the period and what each row shows.
- **Agents:** open sessions of Claude Code, Codex, Cursor, OpenCode and Gemini, with tokens and an estimated cost for Claude Code. A button opens the app the agent runs in.
- **Servers:** open local servers, those from your projects apart from the others, with port, branch, CPU and memory.

### Download

[Download the latest version](https://github.com/felipeselau/lanedeck/releases/latest). It is free, for macOS 14 or later on Macs with Apple silicon.

Apple has not notarised the app, so macOS blocks the first launch. To allow it, open the app once, go to System Settings > Privacy & Security and click Open Anyway. The full steps are in [`docs/INSTALL.md`](docs/INSTALL.md).

### What it reads on your Mac

- The Git repositories in your home folder, with no `fetch`. Desktop, Documents, Downloads and iCloud Drive are read only if you include them.
- Your own processes: folder, command, open ports, CPU and memory.
- Pull requests and checks, through the `gh` you are already signed in to. The app never reads or stores the token.
- Claude Code sessions, through `claude agents --json`. From the session files in `~/.claude/projects`, only identifiers, model and token counts, never the text of conversations.

There is no telemetry, and the app does not ask for the Accessibility permission.

### What it reaches online

- GitHub, through `gh`, for the pull requests and checks of your branches.
- The public list of versions of this repository, at most once a day, to tell you about a new one. The request carries nothing about you or your repositories, and the app downloads and installs nothing. You can turn it off in Settings.
- "Send Feedback" opens a public issue in your browser with only the app and macOS versions filled in. Nothing is sent until you submit it.

Notifications are off at first. When on, they show the branch and the repository, never the conversation with the agent.

### What it changes

Two things only, always after you confirm: stopping a server and removing the folder of a merged branch.

> **Warning:** "Remove Folder" deletes the worktree folder with `git worktree remove`. Files in it that Git ignores, such as `.env` and `node_modules`, are deleted **without going to the Trash**. The app lists them before you confirm. The branch stays in the repository.

### Licence

© 2026 Luiz Felipe Scheffer Selau. **All rights reserved.** The code is public for reference only; there is no licence to copy, modify, distribute or use it commercially without written permission. See [`LICENSE`](LICENSE).
