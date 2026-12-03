//! RageRoom - Starknet (Cairo) version

use starknet::ContractAddress;


// ==================== STRUCTS ====================

#[derive(Drop, Serde, starknet::Store, Copy)]
pub struct UserStats {
    pub owner: ContractAddress,
    pub total_score: u64,
    pub high_score: u64,
    pub exp: u64,
    pub streak: u64,
    pub last_login_day: u64,
    pub cumulative: u64,
    pub last_cumulative_day: u64,
}

#[derive(Drop, Serde, starknet::Store, Copy)]
pub struct LeaderboardEntry {
    pub player: ContractAddress,
    pub score: u64,
}

// ==================== EVENTS ====================

#[derive(Drop, starknet::Event)]
pub struct SessionStarted {
    #[key]
    pub session_id: u64,
    #[key]
    pub player: ContractAddress,
    pub timestamp: u64,
}

#[derive(Drop, starknet::Event)]
pub struct ScoreSubmitted {
    #[key]
    pub player: ContractAddress,
    pub score: u64,
    pub duration: u64,
    pub session_id: u64,
}

// ==================== INTERFACE ====================

#[starknet::interface]
pub trait IRageRoom<TContractState> {
    fn add_admin(ref self: TContractState, new_admin: ContractAddress);
    fn remove_admin(ref self: TContractState, admin_to_remove: ContractAddress);
    fn is_admin(self: @TContractState, account: ContractAddress) -> bool;

    fn initialize_user_stats(ref self: TContractState, player: ContractAddress);
    fn get_user_stats(self: @TContractState, player: ContractAddress) -> UserStats;

    fn start_session(ref self: TContractState, player: ContractAddress) -> u64;
    fn submit_score(
        ref self: TContractState, player: ContractAddress, score: u64, duration: u64, session_id: u64,
    );
    fn daily_login(ref self: TContractState, player: ContractAddress);
    fn cumulative_login(ref self: TContractState, player: ContractAddress);
    fn gain_exp(ref self: TContractState, player: ContractAddress, exp: u64);
    fn record_smashed(ref self: TContractState, count: u64);
    fn record_steps(ref self: TContractState, steps: u64);
    fn update_top_score(ref self: TContractState, player: ContractAddress, score: u64);
    fn update_leaderboard(ref self: TContractState, player: ContractAddress, score: u64);
    fn update_total_leaderboard(ref self: TContractState, player: ContractAddress);

    fn get_owner(self: @TContractState) -> ContractAddress;
    fn get_total_sessions(self: @TContractState) -> u64;
    fn get_total_objects_smashed(self: @TContractState) -> u64;
    fn get_total_steps_walked(self: @TContractState) -> u64;
    
    fn get_leaderboard_len(self: @TContractState) -> u64;
    fn get_leaderboard_entry(self: @TContractState, index: u64) -> LeaderboardEntry;
    fn get_total_leaderboard_len(self: @TContractState) -> u64;
    fn get_total_leaderboard_entry(self: @TContractState, index: u64) -> LeaderboardEntry;
}

// ==================== CONTRACT ====================

#[starknet::contract]
mod rageroom {
    use super::{IRageRoom, UserStats, LeaderboardEntry, SessionStarted, ScoreSubmitted};
    use starknet::{ContractAddress, get_caller_address, get_block_timestamp};
    use starknet::storage::{
        StoragePointerReadAccess, StoragePointerWriteAccess, StoragePathEntry, Map,
    };
    use core::num::traits::Zero;
    use core::array::ArrayTrait;

    #[storage]
    struct Storage {
        owner: ContractAddress,
        admins: Map<ContractAddress, bool>,
        user_stats: Map<ContractAddress, UserStats>,
        total_sessions: u64,
        total_objects_smashed: u64,
        total_steps_walked: u64,
        leaderboard_len: u64,
        total_leaderboard_len: u64,
        leaderboard: Map<u64, LeaderboardEntry>,
        total_leaderboard: Map<u64, LeaderboardEntry>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        SessionStarted: SessionStarted,
        ScoreSubmitted: ScoreSubmitted,
    }

    #[constructor]
    fn constructor(ref self: ContractState, owner: ContractAddress) {
        self.owner.write(owner);
        self.admins.entry(owner).write(true);
        self.total_sessions.write(0);
        self.total_objects_smashed.write(0);
        self.total_steps_walked.write(0);
        self.leaderboard_len.write(0);
        self.total_leaderboard_len.write(0);
    }

    #[generate_trait]
    impl InternalImpl of InternalTrait {
        fn assert_owner(self: @ContractState) {
            let caller = get_caller_address();
            assert(caller == self.owner.read(), 'Unauthorized: not owner');
        }

        fn assert_admin(self: @ContractState) {
            let caller = get_caller_address();
            assert(self.admins.entry(caller).read(), 'Unauthorized: not admin');
        }

        fn assert_user_exists(self: @ContractState, player: ContractAddress) {
            let stats = self.user_stats.entry(player).read();
            assert(!stats.owner.is_zero(), 'User stats not initialized');
        }
    }

    #[abi(embed_v0)]
    impl RageRoomImpl of IRageRoom<ContractState> {
        fn add_admin(ref self: ContractState, new_admin: ContractAddress) {
            self.assert_owner();
            assert(!self.admins.entry(new_admin).read(), 'Already admin');
            self.admins.entry(new_admin).write(true);
        }

        fn remove_admin(ref self: ContractState, admin_to_remove: ContractAddress) {
            self.assert_owner();
            assert(admin_to_remove != self.owner.read(), 'Cannot remove owner');
            assert(self.admins.entry(admin_to_remove).read(), 'Not an admin');
            self.admins.entry(admin_to_remove).write(false);
        }

        fn is_admin(self: @ContractState, account: ContractAddress) -> bool {
            self.admins.entry(account).read()
        }

        fn initialize_user_stats(ref self: ContractState, player: ContractAddress) {
            self.assert_admin();
            let existing = self.user_stats.entry(player).read();
            assert(existing.owner.is_zero(), 'User already initialized');

            let stats = UserStats {
                owner: player,
                total_score: 0,
                high_score: 0,
                exp: 0,
                streak: 0,
                last_login_day: 0,
                cumulative: 0,
                last_cumulative_day: 0,
            };
            self.user_stats.entry(player).write(stats);
        }

        fn get_user_stats(self: @ContractState, player: ContractAddress) -> UserStats {
            self.user_stats.entry(player).read()
        }

        fn start_session(ref self: ContractState, player: ContractAddress) -> u64 {
            self.assert_admin();
            self.assert_user_exists(player);

            let current = self.total_sessions.read();
            self.total_sessions.write(current + 1);

            let timestamp = get_block_timestamp();
            let session_id = timestamp;

            self.emit(Event::SessionStarted(SessionStarted { session_id, player, timestamp }));
            session_id
        }

        fn submit_score(
            ref self: ContractState,
            player: ContractAddress,
            score: u64,
            duration: u64,
            session_id: u64,
        ) {
            self.assert_admin();
            self.assert_user_exists(player);

            let mut stats = self.user_stats.entry(player).read();
            stats.total_score += score;
            if score > stats.high_score {
                stats.high_score = score;
            }
            self.user_stats.entry(player).write(stats);

            self.emit(Event::ScoreSubmitted(ScoreSubmitted { player, score, duration, session_id }));
        }

        fn daily_login(ref self: ContractState, player: ContractAddress) {
            self.assert_admin();
            self.assert_user_exists(player);

            let today = get_block_timestamp() / 86400;
            let mut stats = self.user_stats.entry(player).read();

            if stats.last_login_day != today {
                if stats.last_login_day == today - 1 {
                    stats.streak += 1;
                } else {
                    stats.streak = 1;
                }
                stats.last_login_day = today;
                self.user_stats.entry(player).write(stats);
            }
        }

        fn cumulative_login(ref self: ContractState, player: ContractAddress) {
            self.assert_admin();
            self.assert_user_exists(player);

            let today = get_block_timestamp() / 86400;
            let mut stats = self.user_stats.entry(player).read();

            if stats.last_cumulative_day != today {
                stats.cumulative += 1;
                stats.last_cumulative_day = today;
                self.user_stats.entry(player).write(stats);
            }
        }

        fn gain_exp(ref self: ContractState, player: ContractAddress, exp: u64) {
            self.assert_admin();
            self.assert_user_exists(player);

            let mut stats = self.user_stats.entry(player).read();
            stats.exp += exp;
            self.user_stats.entry(player).write(stats);
        }

        fn record_smashed(ref self: ContractState, count: u64) {
            self.assert_admin();
            let current = self.total_objects_smashed.read();
            self.total_objects_smashed.write(current + count);
        }

        fn record_steps(ref self: ContractState, steps: u64) {
            self.assert_admin();
            let current = self.total_steps_walked.read();
            self.total_steps_walked.write(current + steps);
        }

        fn update_top_score(ref self: ContractState, player: ContractAddress, score: u64) {
            self.assert_admin();
            self.assert_user_exists(player);

            let mut stats = self.user_stats.entry(player).read();
            if score > stats.high_score {
                stats.high_score = score;
                self.user_stats.entry(player).write(stats);
            }
        }

        fn update_leaderboard(ref self: ContractState, player: ContractAddress, score: u64) {
            self.assert_admin();

            let mut entries: Array<LeaderboardEntry> = ArrayTrait::new();
            let old_len = self.leaderboard_len.read();
            let mut i: u64 = 0;
            while i < old_len {
                entries.append(self.leaderboard.entry(i).read());
                i += 1;
            };

            // Add the new high-score entry
            entries.append(LeaderboardEntry { player, score });

            // Sort descending by score (simple insertion sort – fine for ≤51 items)
            let mut sorted: Array<LeaderboardEntry> = ArrayTrait::new();
            let mut j: u32 = 0;
            let len = entries.len();
            while j < len {
                let candidate = *entries.at(j);
                let mut inserted = false;
                let mut k: u32 = 0;
                let mut next_sorted: Array<LeaderboardEntry> = ArrayTrait::new();
                let sorted_len = sorted.len();
                while k < sorted_len {
                    let existing = *sorted.at(k);
                    if !inserted && candidate.score > existing.score {
                        next_sorted.append(candidate);
                        inserted = true;
                    }
                    next_sorted.append(existing);
                    k += 1;
                };
                if !inserted {
                    next_sorted.append(candidate);
                }
                sorted = next_sorted;
                j += 1;
            };

            // Keep top 50 only
            let keep: u32 = if sorted.len() > 50 {
                50
            } else {
                sorted.len()
            };

            let mut w: u64 = 0;
            while w < keep.into() {
                self.leaderboard.entry(w).write(*sorted.at(w.try_into().unwrap()));
                w += 1;
            };
            self.leaderboard_len.write(keep.into());
        }

        fn update_total_leaderboard(ref self: ContractState, player: ContractAddress) {
            self.assert_admin();
            self.assert_user_exists(player);

            let stats = self.user_stats.entry(player).read();
            let new_score = stats.total_score;

            // Rebuild list without this player
            let mut entries: Array<LeaderboardEntry> = ArrayTrait::new();
            let old_len = self.total_leaderboard_len.read();
            let mut i: u64 = 0;
            while i < old_len {
                let e = self.total_leaderboard.entry(i).read();
                if e.player != player {
                    entries.append(e);
                }
                i += 1;
            };

            // Add updated total
            entries.append(LeaderboardEntry { player, score: new_score });

            // Sort descending
            let mut sorted: Array<LeaderboardEntry> = ArrayTrait::new();
            let mut j: u32 = 0;
            let len = entries.len();
            while j < len {
                let candidate = *entries.at(j);
                let mut inserted = false;
                let mut k: u32 = 0;
                let mut next_sorted: Array<LeaderboardEntry> = ArrayTrait::new();
                let sorted_len = sorted.len();
                while k < sorted_len {
                    let existing = *sorted.at(k);
                    if !inserted && candidate.score > existing.score {
                        next_sorted.append(candidate);
                        inserted = true;
                    }
                    next_sorted.append(existing);
                    k += 1;
                };
                if !inserted {
                    next_sorted.append(candidate);
                }
                sorted = next_sorted;
                j += 1;
            };

            // Keep top 50
            let keep: u32 = if sorted.len() > 50 {
                50
            } else {
                sorted.len()
            };

            let mut w: u64 = 0;
            while w < keep.into() {
                self.total_leaderboard.entry(w).write(*sorted.at(w.try_into().unwrap()));
                w += 1;
            };
            self.total_leaderboard_len.write(keep.into());
        }

        // ---------- Views for frontend ----------

        fn get_leaderboard_len(self: @ContractState) -> u64 {
            self.leaderboard_len.read()
        }

        fn get_leaderboard_entry(self: @ContractState, index: u64) -> LeaderboardEntry {
            assert(index < self.leaderboard_len.read(), 'Index out of bounds');
            self.leaderboard.entry(index).read()
        }

        fn get_total_leaderboard_len(self: @ContractState) -> u64 {
            self.total_leaderboard_len.read()
        }

        fn get_total_leaderboard_entry(self: @ContractState, index: u64) -> LeaderboardEntry {
            assert(index < self.total_leaderboard_len.read(), 'Index out of bounds');
            self.total_leaderboard.entry(index).read()
        }

        fn get_owner(self: @ContractState) -> ContractAddress {
            self.owner.read()
        }

        fn get_total_sessions(self: @ContractState) -> u64 {
            self.total_sessions.read()
        }

        fn get_total_objects_smashed(self: @ContractState) -> u64 {
            self.total_objects_smashed.read()
        }

        fn get_total_steps_walked(self: @ContractState) -> u64 {
            self.total_steps_walked.read()
        }
    }
}
