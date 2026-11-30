Покадровый профиль скриптов (мкс/кадр по функциям) без правки проекта:
  cp -r game /tmp/prof
  python3 tests/cpu_prof/instr.py game /tmp/prof animal.gd:_can_step animals.gd:_tick_animals ...   # _process/_physics_process оборачиваются всегда
  cp tests/cpu_prof/drv.gd.txt /tmp/prof/drv.gd && cd /tmp/prof && FR=900 godot --headless --script res://drv.gd | grep PROF
Результат сильно зависит от загрузки машины: сравнивать только прогоны подряд и по числу вызовов.
