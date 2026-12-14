<img src="docs/images/app-icon.png" width="80" height="80" alt="">

# AI Shortcuts

[English](README.md) · **Português (Brasil)**

Selecione um texto em um app do Mac e pressione duas vezes o **Control esquerdo**. O AI Shortcuts revisa o trecho e substitui a seleção no próprio campo em que você estava escrevendo.

<img src="docs/images/actions.png" width="560" alt="Janela de ações do AI Shortcuts com os atalhos de Polish, Fix spelling, Expand, Simplify e Take action.">

## Como executar

Você precisa do macOS 14 ou posterior e do Xcode com as ferramentas de linha de comando.

```sh
git clone https://github.com/JoaoG14/ai-shortcuts.git
cd ai-shortcuts
./Scripts/build-app.sh
open ".build/AI Shortcuts.app"
```

1. Conecte uma conta pela ferramenta de linha de comando (CLI) do provedor. Escolha [ChatGPT](https://developers.openai.com/codex/cli/), [Claude](https://code.claude.com/docs/en/quickstart), [Gemini](https://geminicli.com/docs/get-started/authentication/) ou [Grok](https://docs.x.ai/build/overview). Em **More providers**, você também encontra DeepSeek, OpenCode, Qwen, Ollama, Copilot e Mistral.
2. Em **Ajustes do Sistema → Privacidade e Segurança → Acessibilidade**, autorize o **AI Shortcuts** a ler e substituir o texto selecionado.
3. Selecione uma frase em um campo editável e pressione duas vezes o **Control esquerdo**. Para cancelar durante a revisão, pressione **Esc**.

## Como personalizar os atalhos

Pressione **Tab duas vezes** em um campo editável para usar **Continue writing**. Quando não há texto selecionado, a ação insere uma breve continuação na posição do cursor. Continue digitando para cancelar ou pressione **⌘Z** depois da inserção para desfazer.

Use **Control–Option–O** para abrir uma sessão com o provedor padrão e enviar o trecho selecionado. A ação aparece como **Open in Codex**, **Open in Claude Code** ou com o nome da CLI correspondente.

Clique em uma ação para editar a instrução, gravar um atalho ou escolher o modelo e o nível de esforço. Deixe a instrução em branco para usar o próprio texto selecionado como pedido. Em **Provider**, escolha a conta padrão ou uma CLI conectada para aquela ação. O editor consulta a CLI e mostra os modelos e os níveis de esforço disponíveis. Se não conseguir ler o catálogo, usa uma lista incluída no app.

Em **New action**, crie uma ação com uma instrução como “Transforme estas anotações em uma lista de tarefas”. Escolha o que fazer com a resposta.

- **Replace text** substitui a seleção. Se o trecho for somente leitura, como em uma página da web, o app copia o resultado para a área de transferência.
- **Copy result** copia o texto gerado para a área de transferência.
- **Insert at cursor** insere o resultado na posição do cursor.
- **Open session** inicia uma conversa com a instrução da ação e o trecho selecionado. Em **Settings → Terminal app**, escolha entre os terminais compatíveis instalados no Mac (Terminal, Ghostty e iTerm2). Cada conversa começa em uma pasta própria dentro de `~/Library/Application Support/AI Shortcuts/Sessions/`.

Uma ação **Insert at cursor** pode compartilhar o mesmo atalho com uma ação de seleção. Se houver texto selecionado, o atalho executa **Replace text**, **Copy result** ou **Open session**, conforme a configuração. Se houver apenas o cursor, ele executa **Insert at cursor**.

### Transcrever texto da tela

Pressione **Option–Shift–4** para usar **Transcribe screenshot**. Arraste para selecionar uma área da tela. O AI Shortcuts copia a transcrição para a área de transferência. Para cancelar a seleção, pressione **Esc**. Você pode editar a instrução, o provedor e o atalho dessa ação.

No menu **Input** do editor, você pode incluir a janela ativa em uma ação de texto ou usar uma área da tela como única entrada para **Copy result**. Na primeira vez, o macOS pede permissão para gravar a tela. ChatGPT, Claude, Gemini, Qwen e OpenCode recebem a imagem e precisam de um modelo compatível com imagens. Para os demais provedores, o AI Shortcuts reconhece o texto no próprio Mac e envia o texto ao modelo.

### Preferências e privacidade

Em **Settings → Shortcut toasts**, configure os avisos de sucesso e erro que aparecem no topo da tela.

Feche a janela com **⌘W** ou escolha **Close Window** no menu do Dock. Os atalhos continuam funcionando. Para reabrir a janela, use a barra de menus.

As configurações das ações ficam no Mac. Quando você usa um atalho de texto, o app envia a instrução e o trecho selecionado ao provedor escolhido pela CLI. Para inserir texto na posição do cursor, o app envia o contexto dos parágrafos próximos.

## Controle do computador (beta)

Ative **Settings → Computer use** e escolha **Install** para baixar o [Cua Driver](https://github.com/trycua/cua) (69 MB). O AI Shortcuts verifica o arquivo e instala o driver para uso exclusivo do app em `~/Library/Application Support/AI Shortcuts/CuaDriver/`. O recurso vem desativado. Os demais atalhos funcionam sem o driver.

Em **New action → Computer use**, descreva a tarefa e grave um atalho. Por exemplo, “Preencha os campos vazios com o nome do meu estúdio, Example Studio, e a cidade, São Paulo. Deixe os outros campos em branco.” Use o atalho na janela em que quer executar a tarefa. Você pode mudar de app durante a execução, mas mantenha a aba original aberta. Para cancelar, pressione **Esc** ou escolha **Stop Computer use** na barra de menus.

O AI Shortcuts envia ao provedor a instrução e os textos e controles que a janela expõe pela API de Acessibilidade. O app ignora os campos que identifica como protegidos e não solicita capturas de tela. Use o recurso apenas em janelas cujo conteúdo você aceita compartilhar.

Com a sua aprovação, o recurso pode preencher campos de texto, rolar a página e clicar em controles identificados pelo nome. Se não conseguir confirmar que o texto foi inserido, ele interrompe a tarefa. Alguns controles personalizados e editores na web podem não funcionar.

Desativar o recurso interrompe a tarefa atual e suspende os atalhos de **Computer use** que você salvou. O driver permanece instalado para a próxima vez.

<details>
<summary>Desenvolvimento</summary>

Execute os testes com `swift test`. Para usar o app no dia a dia, mova o aplicativo compilado para a pasta Aplicativos. Para manter a permissão de Acessibilidade entre compilações, use sempre a mesma identidade de assinatura.

```sh
git config --local ditto.signingIdentity "Apple Development: Your Name (ID)"
```

</details>

[Licença MIT](LICENSE) · [Créditos dos ícones dos provedores](Sources/Ditto/Marks/LICENSE)
