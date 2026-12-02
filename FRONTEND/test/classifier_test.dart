// 1. CHANGED THE PACKAGE NAME HERE TO MATCH YOUR PUBSPEC.YAML
import 'package:cbr_citizensense/core/constants.dart';
import 'package:cbr_citizensense/models/models.dart';
import 'package:cbr_citizensense/services/mock_classifier.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  statusTests();

  test('role is decided by email domain', () {
    expect(roleFromEmail('juan@gmail.com'), UserRole.citizen);
    expect(roleFromEmail('maria@staff.com'), UserRole.staff);
    expect(roleFromEmail('boss@admin.com'), UserRole.admin);
    expect(roleFromEmail('x@yahoo.com'), isNull);
    expect(roleFromEmail('@gmail.com'), isNull);
  });

  test('streetlight off for a week and unsafe is High', () {
    final r = MockClassifier.classify(2,
        'The streetlight near the barangay hall has been off for a week, making the area unsafe at night.');
    expect(r.priority, Priority.high);
    expect(r.officeId, 1);
  });

  test('fire report is Critical', () {
    final r =
        MockClassifier.classify(6, 'May sunog sa palengke, delikado kaayo');
    expect(r.priority, Priority.critical);
  });

  test('plain noise complaint is Low', () {
    final r = MockClassifier.classify(
        9, 'Medyo kusog ang tugtog sa kasilinganan karon.');
    expect(r.priority, Priority.low);
  });

  test('category alone gives a baseline result', () {
    final r = MockClassifier.classify(3, '');
    expect(r.triageStatus, 'REJECTED');
  });

  test('metaphorical emergency keywords are rejected as non-civic', () {
    const jokes = [
      'Tabang! Nasunog akong kasingkasing sa kasakit kay nagbuwag mi sa akong uyab diri sa Divisoria.',
      'Baha na po ng luha dito sa kwarto ko kasi hindi pa rin ako pinapansin ng crush ko.',
      'I would like to report a robbery at Gaston Park someone stole my heart and has not returned it.',
      'Ireklamo nako ang mga lamok diri sa among barangay kay sige rag paak bisan walay business permit.',
      'Paki tow naman po yung feelings ko sa kanya illegal parking na kasi masyado.',
      'The sun is way too hot today can the City Engineering Office please turn down the brightness.',
    ];
    for (final text in jokes) {
      expect(MockClassifier.classify(1, text).triageStatus, 'REJECTED',
          reason: text);
    }
  });

  test('routine clogged drainage routes to Engineering', () {
    final r = MockClassifier.classify(
        3, 'Barado ang kanal sa Kauswagan at bumabagal ang daloy ng tubig.');
    expect(r.triageStatus, 'ROUTED');
    expect(r.officeId, 1);
    expect(r.coOfficeIds, isNot(contains(5)));
  });

  test('active flooding keeps CDRRMO as the primary office', () {
    final r = MockClassifier.classify(
        3, 'Aktwal na baha sa Kauswagan at tumataas ang tubig sa mga bahay.');
    expect(r.triageStatus, 'ROUTED');
    expect(r.officeId, 5);
  });
}

void statusTests() {
  group('status transitions', () {
    test('closed has no next status', () {
      expect(allowedNext(ComplaintStatus.closed), isEmpty);
    });
    test('submitted cannot jump straight to closed', () {
      expect(allowedNext(ComplaintStatus.submitted),
          isNot(contains(ComplaintStatus.closed)));
    });
    test('in progress can only be resolved', () {
      expect(
          allowedNext(ComplaintStatus.inProgress), [ComplaintStatus.resolved]);
    });
  });
}
