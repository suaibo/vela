typedef CallCursor = ({String before, String id});
typedef SharedCall = ({
  String id,
  DateTime at,
  int? seconds,
  int turns,
  int saved,
  int limited,
});
typedef SharedCalls = ({List<SharedCall> calls, CallCursor? next});
typedef SharedDay = ({
  String day,
  int turns,
  int knownSeconds,
  int untimedCalls,
  bool? met,
});
typedef SharedFloor = ({int streak, List<SharedDay> days});
