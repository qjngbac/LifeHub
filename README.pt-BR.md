# LifeHub

> Aplicativo Android de gestão da vida pessoal, com prioridade para dados locais e funcionamento offline.

O LifeHub é desenvolvido em Flutter e reúne tarefas, agenda, grade de aulas, finanças, calendário de partidas, notas, viagens e conhecimento para o dia a dia em um único aplicativo. Os dados principais ficam, por padrão, no próprio celular: não é preciso criar conta nem depender de um servidor na nuvem para usar.

- Versão atual do código-fonte: **V1.10.42 (build 64)**, conforme o [`pubspec.yaml`](pubspec.yaml)
- Plataforma suportada: **Android 7.0 (API 24) ou superior**
- Arquitetura do instalador: **arm64-v8a**
- Licença open source: **[MIT License](LICENSE)** ([referência em chinês](docs/许可证中文参考.md))
- Idiomas da interface: **chinês (zh_CN, padrão)** e **português do Brasil (pt_BR)**, selecionável em Configurações

[Ver as Releases no GitHub](https://github.com/qjngbac/LifeHub/releases) · [Instalação e uso](docs/安装与使用.md) · [Registro de alterações](docs/更新日志.md) · [Guia de contribuição](.github/CONTRIBUTING.md)

A versão do código-fonte pode estar à frente dos instaladores pré-compilados nas Releases; para baixar o APK, vale o que estiver listado nas Releases.

## Principais recursos

### Planejamento e execução

- Tarefas, subtarefas, projetos, listas e hábitos
- Agenda com visões diária, semanal e mensal, além de importação e exportação ICS
- Calendário de partidas, registro posterior de resultados e arquivo de competições; importação por texto, área de transferência e OCR de capturas de tela no próprio aparelho, com prévia, edição e verificação de duplicados após o reconhecimento
- Grade de aulas, semanas do semestre, semanas pares/ímpares, aulas duplas e widgets na tela inicial do Android
- Metas de longo prazo, marcos, progresso associado, foco e temporizador, revisões semanais/mensais
- Caixa de entrada, planejamento noturno, automações locais e central unificada de vínculos

### Registros da vida

- Calendário de humor, espaço de relacionamento e datas comemorativas
- Planos de viagem, lugares, despesas de viagem e anexos
- Itens da casa e garantias, vencimento de documentos, lembretes de medicamentos e cartão de emergência local
- Finanças: receitas e despesas, múltiplas contas, orçamentos, transferências, reembolsos, ressarcimentos e importação de extratos
- Retirada de encomendas, progresso de leitura e progresso de filmes/séries

### Materiais e conhecimento offline

- Biblioteca local com notas em texto rico, etiquetas, imagens e anexos de arquivos
- Conhecimento de primeiros socorros e sobrevivência organizado por região
- Base de conhecimento para escolha de itens do dia a dia e informações sobre medicamentos comuns
- Seleção para a vida: guias de itens domésticos, alimentos, frutas e ambiente da casa organizados por fase da vida
- Temporizador de foco com ruído branco integrado
- Piadas e histórias com busca, favoritos, bloqueio e "ler depois" dentro do módulo
- A busca global inclui apenas dados importantes adequados a ela; conteúdo de entretenimento e registros de filmes/séries só são buscáveis dentro dos respectivos módulos

### Gestão de dados

- Backup completo em JSON ou apenas dos dados
- Backup criptografado com senha usando Argon2id e AES-256-GCM
- Restauração com mesclagem, restauração com substituição, verificação antes de restaurar e checagem de integridade dos dados
- Arquivados e excluídos recentemente separados
- Ordenação, fixação, ocultação e restauração do layout padrão dos módulos na página de dados
- Senha secundária local protegendo a entrada de visualização de conteúdo privado; isso não equivale à criptografia de todo o banco de dados

## Limites entre offline e online

Os recursos centrais do LifeHub — tarefas, agenda, grade de aulas, materiais, base de conhecimento, busca e backup — funcionam offline.

Os recursos abaixo precisam de rede ou de capacidades do sistema:

- Clima: a localização é fornecida pelo sistema Android; clima e qualidade do ar vêm do Open-Meteo. Sem rede, o último cache bem-sucedido é mantido.
- Notificações e lembretes: dependem das notificações do Android, dos lembretes precisos, da execução em segundo plano e das políticas de bateria.
- Widgets: fornecidos pelo launcher do Android; o sistema pode adiar a atualização conforme a política de economia de energia.

O aplicativo não exige login e não tem servidor na nuvem próprio. Detalhes na [política de privacidade](docs/隐私说明.md).

## Instalação

1. Nas [Releases](https://github.com/qjngbac/LifeHub/releases), escolha uma versão publicada e baixe o `LifeHub-V<versão>-arm64.apk` correspondente.
2. Abra o APK no gerenciador de arquivos do Android.
3. Se o sistema bloquear, permita temporariamente "instalar aplicativos desconhecidos" apenas para o gerenciador de arquivos atual.
4. Ao abrir pela primeira vez, conceda as permissões de notificação e localização conforme necessário.

Antes de atualizar ou desinstalar, recomenda-se exportar um backup criptografado com senha em "Meu". Desinstalar o aplicativo ou limpar seus dados apaga os dados locais do LifeHub no celular.

Instruções mais completas de configuração no celular em [Instalação e uso](docs/安装与使用.md).

## Uso das permissões

| Permissão ou capacidade do sistema | Uso | Afeta os recursos offline centrais? |
| --- | --- | --- |
| Notificações | Lembretes de tarefas, hábitos, aulas, medicamentos e documentos | Recusar apenas desativa os lembretes |
| Localização | Obter a posição atual e consultar o clima local | Recusar permite usar a região salva ou o cache do clima |
| Rede | Atualizar clima e qualidade do ar | Sem rede, os demais recursos continuam funcionando |
| Segundo plano / retomada na inicialização | Restaurar lembretes, backup automático e widgets | Sujeito às políticas de economia de energia do sistema |

## Desenvolvimento local

### Requisitos de ambiente

- Flutter 3.44.0 ou versão compatível superior
- Dart 3.12.x (o projeto exige `>=3.12.0 <4.0.0`, fornecido com o Flutter SDK)
- JDK 17
- Android SDK; a compilação atual usa a API 36, e as versões efetivas de SDK/NDK são definidas pela configuração Gradle do Flutter
- Aparelho Android arm64 real ou dispositivo de desenvolvimento equivalente

### Dependências e geração de código

```bash
flutter pub get
```

O projeto mantém o `pubspec.lock`, os arquivos gerados do banco de dados e o `third_party/workmanager_android` com correções de compatibilidade. Depois de alterar declarações do banco de dados, gere o código e valide a migração conforme o [guia de contribuição](.github/CONTRIBUTING.md).

### Executar e verificar

```bash
flutter run
flutter analyze
flutter test
```

### Compilar o APK Android

```bash
flutter build apk --release --target-platform android-arm64
```

A configuração de assinatura de release não está no repositório. Copie [`android/key.properties.example`](android/key.properties.example) para `android/key.properties` e preencha o caminho da sua chave e as informações de assinatura. Sem essa configuração, a compilação release falha — ela não volta para a assinatura de depuração. Não faça commit de `key.properties`, `.jks`, `.keystore` ou senhas reais.

Um aplicativo compilado por você a partir do código-fonte usa a sua própria assinatura e, em geral, não pode substituir diretamente a versão oficial assinada pelo autor; exporte um backup antes de trocar o instalador.

## Estrutura de pastas

```text
lifehub/
├─ .github/                  Relatos de problemas, guia de contribuição e política de segurança
├─ android/                  Código nativo Android, notificações e widgets
├─ assets/                   Ícones, áudios e conteúdo da base de conhecimento offline
├─ docs/                     Instalação e uso, privacidade e registro de alterações
├─ integration_test/         Testes de integração
├─ lib/                      Código-fonte do aplicativo Flutter
│  ├─ app/                   Rotas, tema e interface principal
│  ├─ core/                  Banco de dados, backup, notificações e outras bases
│  ├─ features/              Módulos de negócio
│  └─ shared/                Componentes e utilitários comuns
├─ test/                     Testes unitários e de componentes
├─ third_party/              Dependências de compatibilidade no repositório e suas licenças
└─ tool/                     Scripts de geração de conteúdo e checagem de estabilidade
```

## Estado do projeto

Atualmente é mantida a série Android 1.x. Os recursos são ajustados continuamente com o retorno de aparelhos reais; notificações, tarefas em segundo plano e widgets são afetados pelas políticas de economia de energia do sistema. Exporte um backup antes de instalar pacotes com outra assinatura ou pacotes de teste antigos.

O histórico de versões está no [registro de alterações](docs/更新日志.md); instaladores e notas de lançamento ficam nas [Releases](https://github.com/qjngbac/LifeHub/releases).

## Como contribuir

Antes de enviar um problema, leia o [guia de contribuição](.github/CONTRIBUTING.md). Problemas de segurança devem ser relatados de forma privada conforme a [política de segurança](.github/SECURITY.md); não anexe informações reais de saúde, localização, arquivos de backup ou material de assinatura em Issues públicas. As descrições dos commits seguintes devem ser escritas em chinês.

## Aviso

Primeiros socorros, medicamentos, clima e conhecimento para o dia a dia servem apenas para organização de informações e referência em emergências; não substituem o julgamento profissional de médicos, farmacêuticos, socorristas ou autoridades locais. Em uma emergência, entre em contato prioritariamente com os serviços locais de emergência e resgate.

> **Nota sobre idiomas**: A interface do aplicativo está disponível em chinês simplificado (`zh-CN`) e português do Brasil (`pt-BR`). Os guias offline embutidos (primeiros socorros, medicamentos, guia de compras e histórias) permanecem por enquanto em chinês original; contribuições da comunidade são bem-vindas.

## Agradecimentos

- Obrigado a [@suricatosanonimos](https://github.com/suricatosanonimos) pela tradução da interface e documentação em português do Brasil (pt-BR).

## Licença

O LifeHub é publicado sob a [MIT License](LICENSE), com uma [referência da licença em chinês](docs/许可证中文参考.md). As dependências de terceiros continuam sob suas respectivas licenças.
