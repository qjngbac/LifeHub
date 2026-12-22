import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Minimal, backwards-compatible localization for LifeHub.
///
/// The original Chinese (zh_CN) strings remain the source strings in the
/// code and the default locale. [tr] returns the pt-BR translation when
/// the current locale is Portuguese and the original string otherwise, so
/// existing languages keep working exactly as before. Strings that have
/// not been translated yet fall back to the original Chinese text, which
/// lets coverage grow incrementally without breaking any screen.
class AppLocalizations {
  const AppLocalizations(this.locale);

  final Locale locale;

  static const supportedLocales = <Locale>[
    Locale('zh', 'CN'),
    Locale('pt', 'BR'),
  ];

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static AppLocalizations? of(BuildContext context) =>
      Localizations.of<AppLocalizations>(context, AppLocalizations);

  /// Locale most recently applied by the app; used by [tr] in places
  /// where no [BuildContext] is available (label helpers, dialogs).
  static Locale currentLocale = const Locale('zh', 'CN');

  static bool get isPtBr => currentLocale.languageCode == 'pt';

  String translate(String source) =>
      locale.languageCode == 'pt' ? (ptBrStrings[source] ?? source) : source;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      AppLocalizations.supportedLocales
          .any((supported) => supported.languageCode == locale.languageCode);

  @override
  Future<AppLocalizations> load(Locale locale) {
    AppLocalizations.currentLocale = locale;
    return SynchronousFuture<AppLocalizations>(AppLocalizations(locale));
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

/// Translates a Chinese source string to pt-BR when Portuguese is the
/// current locale; returns the source unchanged otherwise.
String tr(String source) => AppLocalizations.isPtBr
    ? (ptBrStrings[source] ?? source)
    : source;

extension AppLocalizationsX on BuildContext {
  String tr(String source) =>
      AppLocalizations.of(this)?.translate(source) ?? source;

  bool get isPtBr => Localizations.localeOf(this).languageCode == 'pt';
}

/// pt-BR translations keyed by the original Chinese source string.
/// Terminology: 日程 = Agenda, 任务 = Tarefas, 提醒 = Lembretes,
/// 设置 = Configurações.
const Map<String, String> ptBrStrings = {
  // Navigation / home
  '今天': 'Hoje',
  '日程': 'Agenda',
  '数据': 'Dados',
  '我的': 'Eu',
  '立即导入': 'Importar agora',
  '已保存到 LifeHub 灵感库': 'Salvo na caixa de ideias do LifeHub',
  '再按一次退出 LifeHub': 'Toque novamente para sair do LifeHub',
  // Life modes
  '生活模式': 'Modos de vida',
  '学生': 'Estudante',
  '工作': 'Trabalho',
  '日常': 'Dia a dia',
  '户外': 'Ao ar livre',
  '学生模式': 'Modo estudante',
  '工作模式': 'Modo trabalho',
  '日常模式': 'Modo dia a dia',
  '户外模式': 'Modo ao ar livre',
  '可同时启用多个模式，只影响展示偏好，不改变历史数据。':
      'Você pode ativar vários modos ao mesmo tempo. Isso só afeta a exibição, sem alterar seus dados.',
  '突出课程与学习任务': 'Destaca aulas e tarefas de estudo',
  '突出项目与会议': 'Destaca projetos e reuniões',
  '突出生活任务与习惯': 'Destaca tarefas do dia a dia e hábitos',
  '突出行程与装备清单': 'Destaca viagens e listas de equipamentos',
  '课程与学习任务优先': 'Aulas e tarefas de estudo primeiro',
  '项目与会议优先': 'Projetos e reuniões primeiro',
  '生活任务与习惯优先': 'Tarefas do dia a dia e hábitos primeiro',
  '行程与装备清单优先': 'Viagens e listas de equipamentos primeiro',
  // Settings (My page)
  '外观与提醒': 'Aparência e lembretes',
  '主题': 'Tema',
  '选择主题': 'Escolher tema',
  '跟随系统': 'Seguir o sistema',
  '浅色': 'Claro',
  '深色': 'Escuro',
  '语言': 'Idioma',
  '选择语言': 'Escolher idioma',
  '通知权限与提醒': 'Permissão de notificações e lembretes',
  '开启权限并重建未来 60 天提醒':
      'Ativar a permissão e recriar os lembretes dos próximos 60 dias',
  '桌面组件与通知隐私': 'Privacidade de widgets e notificações',
  '隐藏课程、日程和任务名称，只保留时间与数量':
      'Oculta nomes de aulas, agenda e tarefas, mantendo só horários e quantidades',
  '提醒中心': 'Central de lembretes',
  '查看未来提醒、错过提醒和关闭状态':
      'Veja lembretes futuros, perdidos e desativados',
  '使用引导': 'Guia de uso',
  '重新查看首页、日程、数据页、提醒和备份说明':
      'Reveja as explicações de início, agenda, dados, lembretes e backup',
  '安全与隐私': 'Segurança e privacidade',
  '二级密码': 'Senha secundária',
  '已开启 · 查看私密便签需验证':
      'Ativada · é preciso verificar para ver notas privadas',
  '未开启 · 查看私密便签暂无保护':
      'Desativada · notas privadas sem proteção por enquanto',
  '本地数据': 'Dados locais',
  '导出 JSON 备份': 'Exportar backup JSON',
  '使用系统文件选择器保存到手机可见位置':
      'Salve em um local visível do celular com o seletor de arquivos',
  '导出密码加密备份': 'Exportar backup criptografado com senha',
  '保护心情、关系空间和附件；密码不会保存，丢失后无法恢复':
      'Protege humor, espaço de relacionamento e anexos; a senha não é salva e, se perdida, não há recuperação',
  '导入 JSON 备份': 'Importar backup JSON',
  '导入前会先自动保存当前数据安全快照':
      'Antes de importar, um retrato de segurança dos dados atuais é salvo automaticamente',
  '恢复最近备份': 'Restaurar backup mais recente',
  '恢复前会要求确认，导入失败不会覆盖现有数据':
      'Pede confirmação antes de restaurar; se a importação falhar, seus dados não são sobrescritos',
  '数据健康检查': 'Verificação de saúde dos dados',
  '检查孤立关联、无效时间和失效提醒':
      'Verifica vínculos órfãos, horários inválidos e lembretes vencidos',
  '日历导入导出': 'Importar/exportar calendário',
  '使用 ICS 文件交换日程，导入前先预览':
      'Troque a agenda com arquivos ICS, com prévia antes de importar',
  '本地自动化': 'Automação local',
  '创建可预览、可关闭并有执行记录的规则':
      'Crie regras com prévia, opção de desativar e registro de execução',
  '自动本地备份': 'Backup local automático',
  '未配置': 'Não configurado',
  '云同步': 'Sincronização na nuvem',
  '未启用 · 当前版本完全离线使用':
      'Desativada · esta versão funciona totalmente offline',
  'LifeHub V1.10.19 · Android · 本地优先':
      'LifeHub · Android · local primeiro',
  '通知权限未开启，其他功能仍可正常使用':
      'A permissão de notificações está desativada; o resto continua funcionando',
  '提醒设置失败，请检查系统通知权限':
      'Falha ao configurar os lembretes. Verifique a permissão de notificações do sistema',
  '隐私设置已保存，系统提醒将在下次刷新时更新':
      'Privacidade salva; os lembretes do sistema serão atualizados na próxima atualização',
  '选择备份内容': 'Escolher conteúdo do backup',
  '完整备份包含附件文件，体积更大；纯数据备份保留附件记录，但不复制附件文件。':
      'O backup completo inclui os arquivos anexados e é maior; o backup só de dados mantém os registros de anexos, sem copiar os arquivos.',
  '取消': 'Cancelar',
  '仅数据': 'Só dados',
  '完整备份': 'Backup completo',
  '备份已保存': 'Backup salvo',
  '备份导出失败，请检查存储空间':
      'Falha ao exportar o backup. Verifique o espaço de armazenamento',
  '选择加密备份内容': 'Escolher conteúdo do backup criptografado',
  '完整备份会把附件内容一并加密；仅数据备份不复制附件文件。':
      'O backup completo criptografa também os anexos; o backup só de dados não copia os arquivos anexados.',
  '加密备份已保存': 'Backup criptografado salvo',
  '加密备份导出失败': 'Falha ao exportar o backup criptografado',
  '导入备份': 'Importar backup',
  '合并导入': 'Importar mesclando',
  '替换导入': 'Importar substituindo',
  '备份合并完成': 'Backup mesclado',
  '备份替换完成': 'Backup substituído',
  '备份已导入，提醒刷新失败；数据已更新':
      'Backup importado, mas os lembretes não atualizaram; os dados foram atualizados',
  '备份无效，当前数据未被修改':
      'Backup inválido; seus dados atuais não foram alterados',
  '设置备份密码': 'Definir senha do backup',
  '输入备份密码': 'Digite a senha do backup',
  '密码不会保存或上传。请自行妥善保管。':
      'A senha não é salva nem enviada. Guarde-a com cuidado.',
  '密码（至少 8 个字符）': 'Senha (mínimo de 8 caracteres)',
  '再次输入密码': 'Digite a senha novamente',
  '密码至少需要 8 个字符': 'A senha precisa de pelo menos 8 caracteres',
  '两次密码不一致': 'As senhas não coincidem',
  '继续导出': 'Continuar exportação',
  '解密': 'Descriptografar',
  '无法读取备份目录': 'Não foi possível ler a pasta de backups',
  '还没有可恢复的备份': 'Ainda não há backup para restaurar',
  '恢复最近备份？': 'Restaurar o backup mais recente?',
  '确认恢复': 'Confirmar restauração',
  '备份恢复完成': 'Backup restaurado',
  '备份已恢复，提醒刷新失败；数据已更新':
      'Backup restaurado, mas os lembretes não atualizaram; os dados foram atualizados',
  '保留备份数': 'Backups mantidos',
  '由 Android 后台调度，具体执行时间可能因省电策略延后。':
      'Agendado em segundo plano pelo Android; o horário exato pode atrasar por causa da economia de bateria.',
  '保存': 'Salvar',
  '自动备份设置已保存': 'Backup automático salvo',
  '关闭': 'Desativado',
  '每天（应用启动时检查）': 'Diariamente (verifica ao abrir o app)',
  '每周（应用启动时检查）': 'Semanalmente (verifica ao abrir o app)',
  // Today
  '添加首页标语': 'Adicionar frase da tela inicial',
  '自定义今天': 'Personalizar Hoje',
  '新建任务': 'Nova tarefa',
  '今天的数据暂时无法加载': 'Não foi possível carregar os dados de hoje',
  '添加任务': 'Adicionar tarefa',
  '今天还没有安排\n从一个简单任务开始吧':
      'Nada agendado para hoje\nComece com uma tarefa simples',
  '当前专注与计时': 'Foco e cronômetro atuais',
  '计时已暂停': 'Cronômetro pausado',
  '正向计时中': 'Cronômetro em andamento',
  '专注已暂停': 'Foco pausado',
  '专注进行中': 'Foco em andamento',
  '记录实际投入时长': 'Registra o tempo realmente investido',
  '暂停': 'Pausar',
  '进行中': 'Em andamento',
  '当前目标': 'Objetivo atual',
  '即将出发': 'Partida em breve',
  '今天出发': 'Parte hoje',
  '即将到来的日子': 'Datas próximas',
  '每年重复': 'Repete todo ano',
  '重要日期': 'Data importante',
  '就是今天': 'É hoje',
  '今日课程': 'Aulas de hoje',
  '时间安排': 'Horários',
  '待办任务': 'Tarefas pendentes',
  '今日习惯': 'Hábitos de hoje',
  '拖动排序，开关控制默认展开':
      'Arraste para reordenar; o interruptor controla o que abre por padrão',
  '完成': 'Concluir',
  '设置首页标语': 'Definir frase da tela inicial',
  '编辑首页标语': 'Editar frase da tela inicial',
  '标语': 'Frase',
  '例如：今天也要稳稳向前': 'Ex.: hoje também vou avançar com calma',
  '专注': 'Foco',
  '目标': 'Objetivos',
  '任务': 'Tarefas',
  '课程': 'Aulas',
  '习惯': 'Hábitos',
  '纪念日': 'Datas comemorativas',
  '旅行': 'Viagens',
  '安排': 'Compromissos',
  '已打卡': 'Registrado',
  '重试': 'Tentar de novo',
  // Data hub / modules
  '管理模块': 'Gerenciar módulos',
  '全局搜索': 'Busca global',
  '恢复或显示模块': 'Restaurar ou mostrar módulos',
  '项目': 'Projetos',
  '清单': 'Listas',
  // Quick create dialogs
  '任务标题': 'Título da tarefa',
  '日期': 'Data',
  '设置时间段': 'Definir horário',
  '不设置时间时，默认在当天完成':
      'Sem horário, a tarefa vence no próprio dia',
  '开始': 'Início',
  '结束': 'Fim',
  '结束时间必须晚于开始时间':
      'O horário de fim precisa ser depois do início',
  '任务已创建': 'Tarefa criada',
  '编辑任务': 'Editar tarefa',
  '项目已创建': 'Projeto criado',
  '新建清单': 'Nova lista',
  '清单名称': 'Nome da lista',
  '清单已创建': 'Lista criada',
  '新建习惯': 'Novo hábito',
  '习惯名称': 'Nome do hábito',
  '习惯已创建': 'Hábito criado',
  '日程已创建': 'Compromisso criado',
  '快速创建': 'Criação rápida',
  '收藏': 'Favoritos',
  '快速收藏': 'Favoritar rápido',
  '笔记或链接': 'Nota ou link',
  '已保存到资料库': 'Salvo na biblioteca',
  // Onboarding
  '先从今天开始': 'Comece por hoje',
  '首页集中显示今天的任务、日程和习惯。完成任务请点勾选框，点击卡片可以继续编辑。':
      'A tela inicial reúne as tarefas, a agenda e os hábitos de hoje. Marque a caixinha para concluir uma tarefa e toque no cartão para continuar editando.',
  '安排日程和课程': 'Organize agenda e aulas',
  '日程适合按时间发生的事情；课程表独立展示，不会把每节课重复塞进日程列表。':
      'A agenda é para compromissos com horário; a grade de aulas é exibida separadamente, sem repetir cada aula na lista da agenda.',
  '按需要整理数据页': 'Organize a página de dados do seu jeito',
  '数据页模块可以固定、排序或隐藏。隐藏只影响入口，不会删除任何本地数据。':
      'Os módulos da página de dados podem ser fixados, reordenados ou ocultados. Ocultar só afeta o atalho, sem apagar nenhum dado local.',
  '提醒与备份都在本地': 'Lembretes e backup ficam no aparelho',
  '通知、桌面组件和备份需要分别开启。建议先导出一次加密备份，并妥善保存密码。':
      'Notificações, widgets e backup precisam ser ativados separadamente. Recomendamos exportar um backup criptografado e guardar bem a senha.',
  '跳过引导': 'Pular o guia',
  '开始使用': 'Começar',
  '下一步': 'Avançar',
  // Calendar
  '天': 'Dia',
  '周': 'Semana',
  '月': 'Mês',
  '回到今天': 'Voltar para hoje',
  '选择日期': 'Escolher data',
  '日': 'dia',
  '日程加载失败，请稍后重试':
      'Falha ao carregar a agenda. Tente novamente em instantes',
  '这个时间段还没有安排': 'Nada agendado neste período',
  '添加日程，按日期安排需要参加的事情。':
      'Adicione compromissos e organize por data o que você precisa fazer.',
  '添加日程': 'Adicionar compromisso',
  '编辑日程': 'Editar compromisso',
  '归档日程': 'Arquivar compromisso',
  '删除日程': 'Excluir compromisso',
  '归档日程？': 'Arquivar este compromisso?',
  '归档': 'Arquivar',
  '删除日程？': 'Excluir este compromisso?',
  '删除后不会出现在搜索或归档中。':
      'Depois de excluído, ele não aparece na busca nem no arquivo.',
  '删除': 'Excluir',
  '重复': 'Repetição',
  '时间重叠': 'Horário sobreposto',
};
