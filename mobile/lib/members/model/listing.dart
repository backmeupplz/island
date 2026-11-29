import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:freezed_annotation/freezed_annotation.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/deployment.dart";

part "listing.freezed.dart";

@freezed
sealed class Inviting with _$Inviting {
  const factory Inviting.idle() = InvitingIdle;

  const factory Inviting.working() = InvitingWorking;

  const factory Inviting.open(InviteResponse invitation) = InvitingOpen;

  const factory Inviting.failed(String detail) = InvitingFailed;
}

@freezed
abstract class NetworkOffer with _$NetworkOffer {
  const factory NetworkOffer({
    required Deployment network,
    required bool fromBuild,
  }) = _NetworkOffer;
}

@freezed
sealed class Listing with _$Listing {
  const factory Listing.loading() = ListingLoading;

  const factory Listing.listed({
    required IList<Member> members,
    required IList<LockKey> offered,
    @Default(IListConst<NetworkOffer>([])) IList<NetworkOffer> networks,
    SignedRoster? proposal,
    String? problem,
    String? detail,
    String? working,
  }) = ListingListed;

  const factory Listing.failed(String detail) = ListingFailed;
}
