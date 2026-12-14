/// Clase general de un tipo de ticket de Jira. Los tipos reales son configurables por
/// proyecto ("Tarea", "Bug", "Historia"…); esto los agrupa para elegir un icono propio
/// de respaldo cuando aún no se tiene el icono oficial.
enum IssueTypeKind { epic, story, task, bug, subtask, other }
