use snforge_std::{
    declare, ContractClassTrait, DeclareResultTrait, start_cheat_caller_address,
    stop_cheat_caller_address, start_cheat_block_timestamp, stop_cheat_block_timestamp,
};
use starknet::ContractAddress;
use rageroom_starknet::rageroom::{
    IRageRoomDispatcher, IRageRoomDispatcherTrait, UserStats,
};

// ==================== Helpers ====================

fn OWNER() -> ContractAddress {
    0x111.try_into().unwrap()
}

fn ADMIN2() -> ContractAddress {
    0x222.try_into().unwrap()
}

fn PLAYER1() -> ContractAddress {
    0x333.try_into().unwrap()
}

fn PLAYER2() -> ContractAddress {
    0x444.try_into().unwrap()
}

fn NON_ADMIN() -> ContractAddress {
    0x555.try_into().unwrap()
}

fn deploy_contract() -> IRageRoomDispatcher {
    let contract = declare("rageroom").unwrap().contract_class();
    let (address, _) = contract.deploy(@array![OWNER().into()]).unwrap();
    IRageRoomDispatcher { contract_address: address }
}

// ==================== Tests ====================

#[test]
fn test_constructor_sets_owner_as_admin() {
    let dispatcher = deploy_contract();

    assert(dispatcher.get_owner() == OWNER(), 'Wrong owner');
    assert(dispatcher.is_admin(OWNER()), 'Owner should be admin');
    assert(!dispatcher.is_admin(ADMIN2()), 'ADMIN2 should not be admin yet');
    assert(dispatcher.get_total_sessions() == 0, 'Sessions should start at 0');
    assert(dispatcher.get_total_objects_smashed() == 0, 'Smashed should start at 0');
    assert(dispatcher.get_total_steps_walked() == 0, 'Steps should start at 0');
}

#[test]
fn test_add_and_remove_admin() {
    let dispatcher = deploy_contract();

    // Only owner can add admin
    start_cheat_caller_address(dispatcher.contract_address, OWNER());
    dispatcher.add_admin(ADMIN2());
    stop_cheat_caller_address(dispatcher.contract_address);

    assert(dispatcher.is_admin(ADMIN2()), 'ADMIN2 should now be admin');

    // Remove admin
    start_cheat_caller_address(dispatcher.contract_address, OWNER());
    dispatcher.remove_admin(ADMIN2());
    stop_cheat_caller_address(dispatcher.contract_address);

    assert(!dispatcher.is_admin(ADMIN2()), 'ADMIN2 should not be admin');
}

#[test]
#[should_panic(expected: ('Unauthorized: not owner',))]
fn test_non_owner_cannot_add_admin() {
    let dispatcher = deploy_contract();

    start_cheat_caller_address(dispatcher.contract_address, NON_ADMIN());
    dispatcher.add_admin(ADMIN2());
}

#[test]
#[should_panic(expected: ('Cannot remove owner',))]
fn test_cannot_remove_owner() {
    let dispatcher = deploy_contract();

    start_cheat_caller_address(dispatcher.contract_address, OWNER());
    dispatcher.remove_admin(OWNER());
}

#[test]
fn test_initialize_user_stats() {
    let dispatcher = deploy_contract();

    start_cheat_caller_address(dispatcher.contract_address, OWNER());
    dispatcher.initialize_user_stats(PLAYER1());
    stop_cheat_caller_address(dispatcher.contract_address);

    let stats = dispatcher.get_user_stats(PLAYER1());
    assert(stats.owner == PLAYER1(), 'Wrong owner in stats');
    assert(stats.total_score == 0, 'total_score should be 0');
    assert(stats.high_score == 0, 'high_score should be 0');
    assert(stats.exp == 0, 'exp should be 0');
    assert(stats.streak == 0, 'streak should be 0');
    assert(stats.cumulative == 0, 'cumulative should be 0');
}

#[test]
#[should_panic(expected: ('Unauthorized: not admin',))]
fn test_non_admin_cannot_initialize_user() {
    let dispatcher = deploy_contract();

    start_cheat_caller_address(dispatcher.contract_address, NON_ADMIN());
    dispatcher.initialize_user_stats(PLAYER1());
}

#[test]
#[should_panic(expected: ('User already initialized',))]
fn test_cannot_initialize_user_twice() {
    let dispatcher = deploy_contract();

    start_cheat_caller_address(dispatcher.contract_address, OWNER());
    dispatcher.initialize_user_stats(PLAYER1());
    dispatcher.initialize_user_stats(PLAYER1()); // should panic
}

#[test]
fn test_submit_score_flow() {
    let dispatcher = deploy_contract();

    start_cheat_caller_address(dispatcher.contract_address, OWNER());
    dispatcher.initialize_user_stats(PLAYER1());

    // Start session
    let session_id = dispatcher.start_session(PLAYER1());
    assert(dispatcher.get_total_sessions() == 1, 'Should have 1 session');

    // Submit score
    dispatcher.submit_score(PLAYER1(), 8500, 180, session_id);

    let stats = dispatcher.get_user_stats(PLAYER1());
    assert(stats.total_score == 8500, 'total_score wrong');
    assert(stats.high_score == 8500, 'high_score wrong');

    // Submit lower score
    dispatcher.submit_score(PLAYER1(), 6200, 150, session_id + 1);
    let stats2 = dispatcher.get_user_stats(PLAYER1());
    assert(stats2.total_score == 14700, 'total should accumulate');
    assert(stats2.high_score == 8500, 'high_score should stay 8500');

    // Submit higher score
    dispatcher.submit_score(PLAYER1(), 9200, 200, session_id + 2);
    let stats3 = dispatcher.get_user_stats(PLAYER1());
    assert(stats3.total_score == 23900, 'total wrong after third');
    assert(stats3.high_score == 9200, 'high_score should update');

    stop_cheat_caller_address(dispatcher.contract_address);
}

#[test]
fn test_daily_and_cumulative_login() {
    let dispatcher = deploy_contract();

    start_cheat_caller_address(dispatcher.contract_address, OWNER());
    dispatcher.initialize_user_stats(PLAYER1());

    // Day 1
    start_cheat_block_timestamp(dispatcher.contract_address, 100000); // some timestamp
    dispatcher.daily_login(PLAYER1());
    dispatcher.cumulative_login(PLAYER1());

    let stats = dispatcher.get_user_stats(PLAYER1());
    assert(stats.streak == 1, 'streak should be 1');
    assert(stats.cumulative == 1, 'cumulative should be 1');

    // Next day (+86400)
    start_cheat_block_timestamp(dispatcher.contract_address, 100000 + 86400);
    dispatcher.daily_login(PLAYER1());
    dispatcher.cumulative_login(PLAYER1());

    let stats2 = dispatcher.get_user_stats(PLAYER1());
    assert(stats2.streak == 2, 'streak should be 2');
    assert(stats2.cumulative == 2, 'cumulative should be 2');

    // Skip a day (+2 days)
    start_cheat_block_timestamp(dispatcher.contract_address, 100000 + 86400 * 3);
    dispatcher.daily_login(PLAYER1());
    dispatcher.cumulative_login(PLAYER1());

    let stats3 = dispatcher.get_user_stats(PLAYER1());
    assert(stats3.streak == 1, 'streak should reset to 1');
    assert(stats3.cumulative == 3, 'cumulative should continue');

    stop_cheat_block_timestamp(dispatcher.contract_address);
    stop_cheat_caller_address(dispatcher.contract_address);
}

#[test]
fn test_record_smashed_and_steps() {
    let dispatcher = deploy_contract();

    start_cheat_caller_address(dispatcher.contract_address, OWNER());

    dispatcher.record_smashed(182);
    dispatcher.record_smashed(184);
    dispatcher.record_smashed(180);
    assert(dispatcher.get_total_objects_smashed() == 546, 'smashed total wrong');

    dispatcher.record_steps(805);
    dispatcher.record_steps(892);
    dispatcher.record_steps(1045);
    assert(dispatcher.get_total_steps_walked() == 2742, 'steps total wrong');

    stop_cheat_caller_address(dispatcher.contract_address);
}

#[test]
#[should_panic(expected: ('Unauthorized: not admin',))]
fn test_non_admin_cannot_submit_score() {
    let dispatcher = deploy_contract();

    // First initialize as owner
    start_cheat_caller_address(dispatcher.contract_address, OWNER());
    dispatcher.initialize_user_stats(PLAYER1());
    stop_cheat_caller_address(dispatcher.contract_address);

    // Now try as non-admin
    start_cheat_caller_address(dispatcher.contract_address, NON_ADMIN());
    dispatcher.submit_score(PLAYER1(), 1000, 60, 1);
}

#[test]
fn test_two_players_scores() {
    let dispatcher = deploy_contract();

    start_cheat_caller_address(dispatcher.contract_address, OWNER());

    dispatcher.initialize_user_stats(PLAYER1());
    dispatcher.initialize_user_stats(PLAYER2());

    dispatcher.submit_score(PLAYER1(), 8500, 180, 1);
    dispatcher.submit_score(PLAYER2(), 9200, 165, 2);
    dispatcher.submit_score(PLAYER1(), 7501, 183, 3);
    dispatcher.submit_score(PLAYER2(), 6200, 195, 4);

    let p1 = dispatcher.get_user_stats(PLAYER1());
    let p2 = dispatcher.get_user_stats(PLAYER2());

    assert(p1.total_score == 16001, 'P1 total wrong');
    assert(p1.high_score == 8500, 'P1 high wrong');
    assert(p2.total_score == 15400, 'P2 total wrong');
    assert(p2.high_score == 9200, 'P2 high wrong');

    stop_cheat_caller_address(dispatcher.contract_address);
}


// ==================== Additional Tests ====================

#[test]
fn test_gain_exp() {
    let dispatcher = deploy_contract();

    start_cheat_caller_address(dispatcher.contract_address, OWNER());
    dispatcher.initialize_user_stats(PLAYER1());

    dispatcher.gain_exp(PLAYER1(), 150);
    dispatcher.gain_exp(PLAYER1(), 80);

    let stats = dispatcher.get_user_stats(PLAYER1());
    assert(stats.exp == 230, 'exp should be 230');

    stop_cheat_caller_address(dispatcher.contract_address);
}

#[test]
fn test_update_top_score() {
    let dispatcher = deploy_contract();

    start_cheat_caller_address(dispatcher.contract_address, OWNER());
    dispatcher.initialize_user_stats(PLAYER1());

    // First score via submit
    dispatcher.submit_score(PLAYER1(), 5000, 120, 1);

    // Manually update top score higher
    dispatcher.update_top_score(PLAYER1(), 7800);
    let stats = dispatcher.get_user_stats(PLAYER1());
    assert(stats.high_score == 7800, 'high_score should update');
    assert(stats.total_score == 5000, 'total should stay same');

    // Lower score should not change high_score
    dispatcher.update_top_score(PLAYER1(), 4000);
    let stats2 = dispatcher.get_user_stats(PLAYER1());
    assert(stats2.high_score == 7800, 'high_score should not decrease');

    stop_cheat_caller_address(dispatcher.contract_address);
}

#[test]
fn test_leaderboard_and_total_leaderboard() {
    let dispatcher = deploy_contract();

    start_cheat_caller_address(dispatcher.contract_address, OWNER());
    dispatcher.initialize_user_stats(PLAYER1());
    dispatcher.initialize_user_stats(PLAYER2());

    // Player 1 scores
    dispatcher.submit_score(PLAYER1(), 8500, 180, 1);
    dispatcher.update_leaderboard(PLAYER1(), 8500);
    dispatcher.update_total_leaderboard(PLAYER1());

    // Player 2 scores higher
    dispatcher.submit_score(PLAYER2(), 9200, 165, 2);
    dispatcher.update_leaderboard(PLAYER2(), 9200);
    dispatcher.update_total_leaderboard(PLAYER2());

    // Player 1 plays again
    dispatcher.submit_score(PLAYER1(), 7500, 170, 3);
    dispatcher.update_leaderboard(PLAYER1(), 7500);
    dispatcher.update_total_leaderboard(PLAYER1());

    // Basic checks
    let p1 = dispatcher.get_user_stats(PLAYER1());
    let p2 = dispatcher.get_user_stats(PLAYER2());

    assert(p1.total_score == 16000, 'P1 total wrong');
    assert(p1.high_score == 8500, 'P1 high wrong');
    assert(p2.total_score == 9200, 'P2 total wrong');
    assert(p2.high_score == 9200, 'P2 high wrong');

    // Note: We currently only append to leaderboard (no sorting yet).
    // When we later add sorting + top-50 logic, we can assert order here.

    stop_cheat_caller_address(dispatcher.contract_address);
}

#[test]
fn test_full_session_flow() {
    let dispatcher = deploy_contract();

    start_cheat_caller_address(dispatcher.contract_address, OWNER());
    dispatcher.initialize_user_stats(PLAYER1());

    // Set a non-zero timestamp so daily/cumulative login works
    start_cheat_block_timestamp(dispatcher.contract_address, 1_700_000_000);

    let session_id = dispatcher.start_session(PLAYER1());
    dispatcher.record_smashed(187);
    dispatcher.record_steps(934);
    dispatcher.submit_score(PLAYER1(), 8800, 195, session_id);
    dispatcher.gain_exp(PLAYER1(), 120);
    dispatcher.daily_login(PLAYER1());
    dispatcher.cumulative_login(PLAYER1());
    dispatcher.update_leaderboard(PLAYER1(), 8800);
    dispatcher.update_total_leaderboard(PLAYER1());

    let stats = dispatcher.get_user_stats(PLAYER1());
    assert(stats.total_score == 8800, 'score wrong');
    assert(stats.high_score == 8800, 'high wrong');
    assert(stats.exp == 120, 'exp wrong');
    assert(stats.streak == 1, 'streak wrong');
    assert(stats.cumulative == 1, 'cumulative wrong');
    assert(dispatcher.get_total_sessions() == 1, 'sessions wrong');
    assert(dispatcher.get_total_objects_smashed() == 187, 'smashed wrong');
    assert(dispatcher.get_total_steps_walked() == 934, 'steps wrong');

    stop_cheat_block_timestamp(dispatcher.contract_address);
    stop_cheat_caller_address(dispatcher.contract_address);
}


// ==================== Leaderboard capacity & ordering ====================

#[test]
fn test_continuous_entries_descending() {
    let dispatcher = deploy_contract();

    // Five players we rotate through
    let p1 = PLAYER1();
    let p2 = PLAYER2();
    let p3: ContractAddress = 0x5555.try_into().unwrap();
    let p4: ContractAddress = 0x6666.try_into().unwrap();
    let p5: ContractAddress = 0x7777.try_into().unwrap();
    let players = array![p1, p2, p3, p4, p5];

    start_cheat_caller_address(dispatcher.contract_address, OWNER());

    // Init all five
    let mut i: u32 = 0;
    while i < 5 {
        dispatcher.initialize_user_stats(*players.at(i));
        i += 1;
    };

    // 52 entries: scores 155, 154, 153, ... 104
    // Highest are the earliest; the last two (105, 104) must be dropped.
    let mut n: u64 = 0;
    while n < 52 {
        let score = 155_u64 - n;
        let player = *players.at((n % 5).try_into().unwrap());
        dispatcher.update_leaderboard(player, score);
        n += 1;
    };

    // Length must stay at 50
    let len = dispatcher.get_leaderboard_len();
    assert(len == 50, 'len must be 50');

    // Board must be exactly 155..106 (descending)
    let mut idx: u64 = 0;
    while idx < 50 {
        let entry = dispatcher.get_leaderboard_entry(idx);
        let expected = 155_u64 - idx;
        assert(entry.score == expected, 'wrong score at index');
        idx += 1;
    };

    // Explicitly: lowest kept is 106, 105 and 104 are gone
    let last = dispatcher.get_leaderboard_entry(49);
    assert(last.score == 106, 'last should be 106');

    // Sanity: nothing below 106 should appear
    let mut j: u64 = 0;
    while j < 50 {
        let e = dispatcher.get_leaderboard_entry(j);
        assert(e.score >= 106, 'score below 106 found');
        assert(e.score <= 155, 'score above 155 found');
        j += 1;
    };

    stop_cheat_caller_address(dispatcher.contract_address);
}

#[test]
fn test_continuous_entries_ascending() {
    let dispatcher = deploy_contract();

    let p1 = PLAYER1();
    let p2 = PLAYER2();
    let p3: ContractAddress = 0x5555.try_into().unwrap();
    let p4: ContractAddress = 0x6666.try_into().unwrap();
    let p5: ContractAddress = 0x7777.try_into().unwrap();
    let players = array![p1, p2, p3, p4, p5];

    start_cheat_caller_address(dispatcher.contract_address, OWNER());

    let mut i: u32 = 0;
    while i < 5 {
        dispatcher.initialize_user_stats(*players.at(i));
        i += 1;
    };

    // 52 entries: scores 155, 156, 157, ... 206
    // Lowest are the earliest; the first two (155, 156) must be dropped.
    // Top 50 should be 157..206 (descending on the board).
    let mut n: u64 = 0;
    while n < 52 {
        let score = 155_u64 + n;
        let player = *players.at((n % 5).try_into().unwrap());
        dispatcher.update_leaderboard(player, score);
        n += 1;
    };

    let len = dispatcher.get_leaderboard_len();
    assert(len == 50, 'len must be 50');

    // Board should be 206, 205, ..., 157
    let mut idx: u64 = 0;
    while idx < 50 {
        let entry = dispatcher.get_leaderboard_entry(idx);
        let expected = 206_u64 - idx;
        assert(entry.score == expected, 'wrong score at index');
        idx += 1;
    };

    // First two submitted (155, 156) must NOT appear
    let mut found_155 = false;
    let mut found_156 = false;
    let mut k: u64 = 0;
    while k < 50 {
        let e = dispatcher.get_leaderboard_entry(k);
        if e.score == 155 {
            found_155 = true;
        }
        if e.score == 156 {
            found_156 = true;
        }
        k += 1;
    };
    assert(!found_155, '155 should have been dropped');
    assert(!found_156, '156 should have been dropped');

    // Lowest kept is 157
    let last = dispatcher.get_leaderboard_entry(49);
    assert(last.score == 157, 'last should be 157');

    stop_cheat_caller_address(dispatcher.contract_address);
}
