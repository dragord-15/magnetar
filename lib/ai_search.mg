// ============================================================================
// Magnetar Standard Library: AI Search & Heuristics (lib/ai_search.mg)
//
// Classical & Heuristic Artificial Intelligence Algorithms:
//   1. A* Pathfinding (Grid Graph Search with Manhattan/Euclidean heuristics)
//   2. Minimax with Alpha-Beta Pruning (Adversarial Search for Two-Player Games)
//   3. Genetic Algorithms (Evolutionary Search & Optimization)
// ============================================================================

extern fn sqrt(float x) -> float;
extern fn rand_int() -> int;

// -------------------------------------------------------------
// 1. A* Pathfinding (Grid Graph Search)
// -------------------------------------------------------------

fn astar_manhattan(int r1, int c1, int r2, int c2) -> int {
    int dr = r1 - r2;
    int dc = c1 - c2;
    if (dr < 0) { dr = 0 - dr; }
    if (dc < 0) { dc = 0 - dc; }
    return dr + dc;
}

// Solves grid pathfinding from (start_r, start_c) to (goal_r, goal_c).
// grid: array of size [rows * cols], 0 = walkable, 1 = obstacle
// out_path_r, out_path_c: output buffers to store path coordinates
// returns: path length, or -1 if no path found.
fn astar_search(int* grid, int rows, int cols, int start_r, int start_c, int goal_r, int goal_c, int* out_path_r, int* out_path_c) -> int {
    int total = rows * cols;
    int* g_score = alloc<int>(total);
    int* f_score = alloc<int>(total);
    int* par_r = alloc<int>(total);
    int* par_c = alloc<int>(total);
    int* state = alloc<int>(total); // 0=unvisited, 1=open, 2=closed

    for (int r = 0; r < rows; r = r + 1) {
        for (int c = 0; c < cols; c = c + 1) {
            int idx = r * cols + c;
            g_score[idx] = 999999;
            f_score[idx] = 999999;
            par_r[idx] = 0 - 1;
            par_c[idx] = 0 - 1;
            state[idx] = 0;
        }
    }

    int start_idx = start_r * cols + start_c;
    g_score[start_idx] = 0;
    f_score[start_idx] = astar_manhattan(start_r, start_c, goal_r, goal_c);
    state[start_idx] = 1; // open

    int found = 0;

    while (found == 0) {
        // Find node with lowest f in open set
        int best_idx = 0 - 1;
        int min_f = 999999;

        for (int i = 0; i < total; i = i + 1) {
            if (state[i] == 1 && f_score[i] < min_f) {
                min_f = f_score[i];
                best_idx = i;
            }
        }

        // If no open node exists, no path
        if (best_idx < 0) {
            free(g_score);
            free(f_score);
            free(par_r);
            free(par_c);
            free(state);
            return 0 - 1;
        }

        int cur_r = best_idx / cols;
        int cur_c = best_idx % cols;
        state[best_idx] = 2; // closed

        // Check if goal reached
        if (cur_r == goal_r && cur_c == goal_c) {
            found = 1;
            break;
        }

        // 4-directional neighbors: Up, Down, Left, Right
        int dr[4] = {-1, 1, 0, 0};
        int dc[4] = {0, 0, -1, 1};

        for (int dir = 0; dir < 4; dir = dir + 1) {
            int nr = cur_r + dr[dir];
            int nc = cur_c + dc[dir];

            if (nr >= 0 && nr < rows && nc >= 0 && nc < cols) {
                int n_idx = nr * cols + nc;
                if (grid[n_idx] == 0 && state[n_idx] != 2) {
                    int tentative_g = g_score[best_idx] + 1;
                    if (tentative_g < g_score[n_idx]) {
                        par_r[n_idx] = cur_r;
                        par_c[n_idx] = cur_c;
                        g_score[n_idx] = tentative_g;
                        int h = astar_manhattan(nr, nc, goal_r, goal_c);
                        f_score[n_idx] = tentative_g + h;
                        state[n_idx] = 1; // open
                    }
                }
            }
        }
    }

    // Reconstruct path backwards from goal to start
    int path_len = 0;
    int curr_r = goal_r;
    int curr_c = goal_c;

    int* temp_r = alloc<int>(total);
    int* temp_c = alloc<int>(total);

    while (curr_r != 0 - 1 && curr_c != 0 - 1) {
        temp_r[path_len] = curr_r;
        temp_c[path_len] = curr_c;
        path_len = path_len + 1;

        if (curr_r == start_r && curr_c == start_c) {
            break;
        }

        int c_idx = curr_r * cols + curr_c;
        curr_r = par_r[c_idx];
        curr_c = par_c[c_idx];
    }

    // Reverse to get path from start to goal
    for (int i = 0; i < path_len; i = i + 1) {
        out_path_r[i] = temp_r[path_len - 1 - i];
        out_path_c[i] = temp_c[path_len - 1 - i];
    }

    free(temp_r);
    free(temp_c);
    free(g_score);
    free(f_score);
    free(par_r);
    free(par_c);
    free(state);

    return path_len;
}

// -------------------------------------------------------------
// 2. Minimax with Alpha-Beta Pruning (Game AI)
// -------------------------------------------------------------

// Tic-Tac-Toe state evaluator
// Board: 9 integers. 0 = empty, 1 = 'X' (AI), -1 = 'O' (Human)
fn tictactoe_check_winner(int* b) -> int {
    // Rows
    for (int r = 0; r < 3; r = r + 1) {
        int s = b[r * 3 + 0] + b[r * 3 + 1] + b[r * 3 + 2];
        if (s == 3)  { return 1; }
        if (s == -3) { return -1; }
    }
    // Cols
    for (int c = 0; c < 3; c = c + 1) {
        int s = b[0 + c] + b[3 + c] + b[6 + c];
        if (s == 3)  { return 1; }
        if (s == -3) { return -1; }
    }
    // Diagonals
    int d1 = b[0] + b[4] + b[8];
    if (d1 == 3)  { return 1; }
    if (d1 == -3) { return -1; }

    int d2 = b[2] + b[4] + b[6];
    if (d2 == 3)  { return 1; }
    if (d2 == -3) { return -1; }

    return 0; // No winner yet
}

fn tictactoe_is_full(int* b) -> bool {
    for (int i = 0; i < 9; i = i + 1) {
        if (b[i] == 0) { return false; }
    }
    return true;
}

// Minimax with Alpha-Beta Pruning:
// Returns the optimal score for the current player
fn minimax_alphabeta(int* b, int depth, bool is_maximizing, int alpha, int beta) -> int {
    int winner = tictactoe_check_winner(b);
    if (winner == 1)  { return 10 - depth; }
    if (winner == -1) { return depth - 10; }
    if (tictactoe_is_full(b)) { return 0; }

    if (is_maximizing) {
        int max_eval = -9999;
        for (int i = 0; i < 9; i = i + 1) {
            if (b[i] == 0) {
                b[i] = 1; // AI move
                int ev = minimax_alphabeta(b, depth + 1, false, alpha, beta);
                b[i] = 0; // undo
                if (ev > max_eval) { max_eval = ev; }
                if (ev > alpha)    { alpha = ev; }
                if (beta <= alpha) { break; } // Alpha-Beta cutoff
            }
        }
        return max_eval;
    } else {
        int min_eval = 9999;
        for (int i = 0; i < 9; i = i + 1) {
            if (b[i] == 0) {
                b[i] = -1; // Opponent move
                int ev = minimax_alphabeta(b, depth + 1, true, alpha, beta);
                b[i] = 0; // undo
                if (ev < min_eval) { min_eval = ev; }
                if (ev < beta)     { beta = ev; }
                if (beta <= alpha) { break; } // Alpha-Beta cutoff
            }
        }
        return min_eval;
    }
}

// Returns best move (index 0..8) for AI player ('1')
fn tictactoe_best_move(int* b) -> int {
    int best_val = -9999;
    int best_move = 0 - 1;

    for (int i = 0; i < 9; i = i + 1) {
        if (b[i] == 0) {
            b[i] = 1;
            int move_val = minimax_alphabeta(b, 0, false, -9999, 9999);
            b[i] = 0;
            if (move_val > best_val) {
                best_val = move_val;
                best_move = i;
            }
        }
    }
    return best_move;
}

// -------------------------------------------------------------
// 3. Genetic Algorithm (Evolutionary AI Optimizer)
// -------------------------------------------------------------

struct GeneticOptimizer {
    int pop_size;
    int chromosome_len;
    float mutation_rate;
    int* population; // pop_size * chromosome_len
    int* fitnesses;  // pop_size
    int best_fitness;
    int best_index;
};

fn ga_init(GeneticOptimizer* ga, int pop_size, int chromosome_len, float mutation_rate) -> void {
    ga.pop_size = pop_size;
    ga.chromosome_len = chromosome_len;
    ga.mutation_rate = mutation_rate;
    ga.best_fitness = -999999;
    ga.best_index = 0;

    ga.population = alloc<int>(pop_size * chromosome_len);
    ga.fitnesses = alloc<int>(pop_size);

    int* pop = ga.population;
    for (int i = 0; i < pop_size * chromosome_len; i = i + 1) {
        int r = rand_int() % 2;
        if (r < 0) { r = 0 - r; }
        pop[i] = r; // 0 or 1 binary gene
    }
}

// One-Max problem benchmark: count number of 1s in chromosome
fn ga_default_eval(int* pop, int offset, int len) -> int {
    int score = 0;
    for (int j = 0; j < len; j = j + 1) {
        score = score + pop[offset + j];
    }
    return score;
}

fn ga_evaluate(GeneticOptimizer* ga) -> void {
    int* pop = ga.population;
    int* fit = ga.fitnesses;
    int l = ga.chromosome_len;

    ga.best_fitness = -999999;
    for (int i = 0; i < ga.pop_size; i = i + 1) {
        int f = ga_default_eval(pop, i * l, l);
        fit[i] = f;
        if (f > ga.best_fitness) {
            ga.best_fitness = f;
            ga.best_index = i;
        }
    }
}

// Tournament selection: pick best of 2 random candidates
fn ga_select_parent(GeneticOptimizer* ga) -> int {
    int r1 = rand_int() % ga.pop_size;
    if (r1 < 0) { r1 = 0 - r1; }
    int r2 = rand_int() % ga.pop_size;
    if (r2 < 0) { r2 = 0 - r2; }

    int* fit = ga.fitnesses;
    if (fit[r1] > fit[r2]) { return r1; }
    return r2;
}

fn ga_evolve(GeneticOptimizer* ga, int generations) -> void {
    int l = ga.chromosome_len;
    int pop_size = ga.pop_size;
    int* new_pop = alloc<int>(pop_size * l);

    for (int gen = 0; gen < generations; gen = gen + 1) {
        ga_evaluate(ga);

        if (ga.best_fitness == l) {
            // Optimal fitness reached
            break;
        }

        int* pop = ga.population;

        // Elitism: carry over best individual directly
        for (int j = 0; j < l; j = j + 1) {
            new_pop[0 * l + j] = pop[ga.best_index * l + j];
        }

        // Generate rest of population
        for (int i = 1; i < pop_size; i = i + 1) {
            int p1 = ga_select_parent(ga);
            int p2 = ga_select_parent(ga);

            // Single-point crossover
            int crossover_point = rand_int() % l;
            if (crossover_point < 0) { crossover_point = 0 - crossover_point; }

            for (int j = 0; j < l; j = j + 1) {
                int gene = 0;
                if (j < crossover_point) {
                    gene = pop[p1 * l + j];
                } else {
                    gene = pop[p2 * l + j];
                }

                // Mutation
                int r_mut = rand_int() % 100;
                if (r_mut < 0) { r_mut = 0 - r_mut; }
                if (r_mut < 5) { // 5% mutation
                    gene = 1 - gene;
                }

                new_pop[i * l + j] = gene;
            }
        }

        // Copy new population
        for (int k = 0; k < pop_size * l; k = k + 1) {
            pop[k] = new_pop[k];
        }
    }

    ga_evaluate(ga);
    free(new_pop);
}

fn ga_free(GeneticOptimizer* ga) -> void {
    if (ga.population != null) { free(ga.population); ga.population = null; }
    if (ga.fitnesses != null)  { free(ga.fitnesses);  ga.fitnesses = null; }
}
