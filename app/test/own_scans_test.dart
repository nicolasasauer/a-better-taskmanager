import 'package:a_better_taskmanager/src/model/own_scans.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('spans of manual and daily analyses, also for past moments', () {
    var now = 1000;
    final log = OwnScanLog(now: () => now);
    expect(log.rootDuring(0, 5000), isNull);

    log.manualStarted(r'C:\');
    now = 3000;
    log.noteDaily(r'D:\'); // the manual one comes first
    expect(log.running, r'C:\');
    log.manualEnded();
    expect(log.running, r'D:\');
    now = 5000;
    log.noteDaily(null);
    expect(log.running, isNull);

    expect(log.rootDuring(1500, 2500), r'C:\');
    expect(log.rootDuring(3500, 4500), r'D:\');
    expect(log.rootDuring(5000, 6000), isNull);
    expect(log.rootDuring(0, 999), isNull);
  });

  test('only a bounded number of spans is kept', () {
    var now = 0;
    final log = OwnScanLog(now: () => now);
    for (var i = 0; i < OwnScanLog.kept + 10; i++) {
      now = i * 10;
      log.manualStarted('/r$i');
      now = i * 10 + 5;
      log.manualEnded();
    }
    expect(log.rootDuring(0, 50), isNull);
    expect(log.rootDuring(now - 5, now), '/r${OwnScanLog.kept + 9}');
  });

  test('a path is matched to the drive carrying its letter', () {
    const names = ['0 C:', '1 D: E:', 'nvme0n1'];
    expect(driveOfPath(r'C:\Users\demo', names), '0 C:');
    expect(driveOfPath(r'e:\', names), '1 D: E:');
    expect(driveOfPath(r'F:\', names), isNull);
    expect(driveOfPath('/home/demo', names), isNull);
  });
}
