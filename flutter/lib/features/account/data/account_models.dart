import '../../../core/json.dart';

enum CompanyRole { owner, employee }

CompanyRole roleFrom(String v) => v == 'owner' ? CompanyRole.owner : CompanyRole.employee;

class Membership {
  Membership.fromJson(Json j)
    : id = integer(j, 'id'),
      name = str(j, 'name'),
      role = roleFrom(str(j, 'role')),
      isBuyer = flag(j, 'is_buyer'),
      isSupplier = flag(j, 'is_supplier'),
      suspended = str(j, 'status') == 'suspended',
      verification = str(j, 'verification');

  final int id;
  final String name;
  final CompanyRole role;
  final bool isBuyer;
  final bool isSupplier;
  final bool suspended;

  /// none, draft, in_review, needs_changes, approved, rejected, reverification.
  final String verification;

  bool get isOwner => role == CompanyRole.owner;
}

/// `GET /me`: who is signed in and what the server lets them do.
class Me {
  Me.fromJson(Json j)
    : id = integer(j, 'id'),
      fullName = str(j, 'full_name'),
      email = strOrNull(j, 'email'),
      phone = strOrNull(j, 'phone'),
      platformRoles = strings(j, 'platform_roles'),
      platformPermissions = strings(j, 'platform_permissions'),
      companies = asJsonList(j['companies']).map(Membership.fromJson).toList(),
      activeCompanyId = intOrNull(j, 'active_company_id'),
      pendingInvitations = intOrNull(j, 'pending_invitations') ?? 0;

  final int id;
  final String fullName;
  final String? email;
  final String? phone;

  /// `mrx`, `admin`: platform staff, separate from companies.
  final List<String> platformRoles;

  /// `catalog.moderate`, `catalog.categories`, `catalog.brands`.
  final List<String> platformPermissions;
  final List<Membership> companies;
  final int? activeCompanyId;
  final int pendingInvitations;

  Membership? get activeCompany {
    for (final c in companies) {
      if (c.id == activeCompanyId) return c;
    }
    return null;
  }

  bool get isPlatformStaff => platformRoles.isNotEmpty || platformPermissions.isNotEmpty;
}

class SessionInfo {
  SessionInfo.fromJson(Json j)
    : id = integer(j, 'id'),
      userAgent = str(j, 'user_agent'),
      createdAt = date(j, 'created_at')!,
      lastSeenAt = date(j, 'last_seen_at')!,
      current = flag(j, 'current');

  final int id;
  final String userAgent;
  final DateTime createdAt;
  final DateTime lastSeenAt;
  final bool current;
}

class CompanyDetails {
  const CompanyDetails({
    required this.name,
    required this.bin,
    required this.city,
    required this.legalAddress,
    required this.actualAddress,
    required this.workPhone,
    required this.representativeName,
    required this.isBuyer,
    required this.isSupplier,
  });

  CompanyDetails.fromJson(Json j)
    : name = str(j, 'name'),
      bin = str(j, 'bin'),
      city = str(j, 'city'),
      legalAddress = str(j, 'legal_address'),
      actualAddress = str(j, 'actual_address'),
      workPhone = str(j, 'work_phone'),
      representativeName = str(j, 'representative_name'),
      isBuyer = flag(j, 'is_buyer'),
      isSupplier = flag(j, 'is_supplier');

  final String name;
  final String bin;
  final String city;
  final String legalAddress;
  final String actualAddress;
  final String workPhone;
  final String representativeName;
  final bool isBuyer;
  final bool isSupplier;

  Json toJson() => {
    'name': name,
    'bin': bin,
    'city': city,
    'legal_address': legalAddress,
    'actual_address': actualAddress,
    'work_phone': workPhone,
    'representative_name': representativeName,
    'is_buyer': isBuyer,
    'is_supplier': isSupplier,
  };
}

class Company extends CompanyDetails {
  Company.fromJson(super.j)
    : id = integer(j, 'id'),
      suspended = str(j, 'status') == 'suspended',
      verification = str(j, 'verification'),
      role = roleFrom(str(j, 'role')),
      super.fromJson();

  final int id;
  final bool suspended;
  final String verification;
  final CompanyRole role;
}

class CompanyMember {
  CompanyMember.fromJson(Json j)
    : userId = integer(j, 'user_id'),
      fullName = str(j, 'full_name'),
      role = roleFrom(str(j, 'role')),
      email = strOrNull(j, 'email'),
      phone = strOrNull(j, 'phone'),
      isMe = flag(j, 'is_me');

  final int userId;
  final String fullName;
  final CompanyRole role;

  /// Present for owners only.
  final String? email;
  final String? phone;
  final bool isMe;
}

class MyInvitation {
  MyInvitation.fromJson(Json j)
    : id = integer(j, 'id'),
      companyName = str(j, 'company_name'),
      bin = strOrNull(j, 'bin'),
      invitedBy = strOrNull(j, 'invited_by'),
      expiresAt = date(j, 'expires_at')!;

  final int id;
  final String companyName;
  final String? bin;
  final String? invitedBy;
  final DateTime expiresAt;
}

class VerificationDocument {
  VerificationDocument.fromJson(Json j)
    : id = integer(j, 'id'),
      kind = str(j, 'kind'),
      filename = str(j, 'filename'),
      size = integer(j, 'size'),
      createdAt = date(j, 'created_at')!;

  final int id;
  final String kind;
  final String filename;
  final int size;
  final DateTime createdAt;
}

class VerificationEvent {
  VerificationEvent.fromJson(Json j)
    : id = integer(j, 'id'),
      submissionNo = integer(j, 'submission_no'),
      action = str(j, 'action'),
      comment = str(j, 'comment'),
      createdAt = date(j, 'created_at')!;

  final int id;
  final int submissionNo;
  final String action;
  final String comment;
  final DateTime createdAt;
}

class CompanyVerification {
  CompanyVerification.fromJson(Json j)
    : status = str(j, 'status'),
      comment = str(j, 'comment'),
      submittedAt = date(j, 'submitted_at'),
      decidedAt = date(j, 'decided_at'),
      canEdit = flag(j, 'can_edit'),
      requisites = CompanyDetails.fromJson(asJson(j['requisites'])),
      documents = asJsonList(j['documents']).map(VerificationDocument.fromJson).toList(),
      events = asJsonList(j['events']).map(VerificationEvent.fromJson).toList();

  final String status;
  final String comment;
  final DateTime? submittedAt;
  final DateTime? decidedAt;
  final bool canEdit;
  final CompanyDetails requisites;
  final List<VerificationDocument> documents;
  final List<VerificationEvent> events;
}

/// Channels that can receive confirmation codes right now.
class DeliveryOptions {
  DeliveryOptions.fromJson(Json j) : email = flag(j, 'email'), phone = flag(j, 'phone');

  final bool email;
  final bool phone;
}
