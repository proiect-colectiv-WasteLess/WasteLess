package ro.wasteless.auth.infrastructure;

import java.util.Optional;
import java.util.UUID;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import ro.wasteless.auth.domain.UserLocation;

public interface UserLocationRepository extends JpaRepository<UserLocation, UUID> {
  @Query(
      "select l from UserLocation l join User u on u.id = l.userId where u.id = :userId and u.locationSharingEnabled = true and u.deletedAt is null and u.status = ro.wasteless.auth.domain.UserStatus.ACTIVE")
  Optional<UserLocation> findConsentedByUserId(UUID userId);
}
