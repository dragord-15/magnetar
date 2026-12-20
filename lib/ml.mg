// ============================================================================
// Magnetar Standard Library: Machine Learning (lib/ml.mg)
//
// Comprehensive Machine Learning toolkit for Magnetar:
//   - Tensors & Matrices: allocation, math, multiplication, transposition
//   - Vector Operations: dot product, Euclidean distance, statistics
//   - Feature Scalers: StandardScaler (Z-score), MinMaxScaler
//   - Supervised Learning:
//       * Linear Regression (Gradient Descent)
//       * Logistic Regression (Binary classification with Sigmoid)
//       * K-Nearest Neighbors (KNN)
//   - Unsupervised Learning:
//       * K-Means Clustering
//   - Evaluation Metrics:
//       * Regression: MSE, RMSE, MAE, R² Score
//       * Classification: Accuracy, Confusion Matrix (TP, FP, TN, FN)
// ============================================================================

extern fn sqrt(float x) -> float;
extern fn exp(float x) -> float;
extern fn log(float x) -> float;
extern fn pow(float x, float y) -> float;
extern fn rand_int() -> int;

// -------------------------------------------------------------
// 1. Basic Math Utilities
// -------------------------------------------------------------

fn ml_abs(float x) -> float {
    if (x < 0.0) {
        return 0.0 - x;
    }
    return x;
}

fn ml_max(float a, float b) -> float {
    if (a > b) {
        return a;
    }
    return b;
}

fn ml_min(float a, float b) -> float {
    if (a < b) {
        return a;
    }
    return b;
}

fn ml_clamp(float v, float low, float high) -> float {
    if (v < low) {
        return low;
    }
    if (v > high) {
        return high;
    }
    return v;
}

fn ml_sigmoid(float z) -> float {
    if (z < -45.0) {
        return 0.0;
    }
    if (z > 45.0) {
        return 1.0;
    }
    return 1.0 / (1.0 + exp(0.0 - z));
}

fn ml_rand_uniform(float min_val, float max_val) -> float {
    int r = rand_int() % 10000;
    if (r < 0) {
        r = 0 - r;
    }
    float fr = cast<float>(r);
    float ratio = fr / 10000.0;
    return min_val + ratio * (max_val - min_val);
}

// -------------------------------------------------------------
// 2. Vector Operations
// -------------------------------------------------------------

fn vec_dot(float* a, float* b, int n) -> float {
    float sum = 0.0;
    for (int i = 0; i < n; i = i + 1) {
        sum = sum + a[i] * b[i];
    }
    return sum;
}

fn vec_dist_sq(float* a, float* b, int n) -> float {
    float sum = 0.0;
    for (int i = 0; i < n; i = i + 1) {
        float diff = a[i] - b[i];
        sum = sum + diff * diff;
    }
    return sum;
}

fn vec_dist(float* a, float* b, int n) -> float {
    return sqrt(vec_dist_sq(a, b, n));
}

fn vec_mean(float* v, int n) -> float {
    if (n <= 0) {
        return 0.0;
    }
    float sum = 0.0;
    for (int i = 0; i < n; i = i + 1) {
        sum = sum + v[i];
    }
    float fn_val = cast<float>(n);
    return sum / fn_val;
}

fn vec_variance(float* v, int n) -> float {
    if (n <= 1) {
        return 0.0;
    }
    float m = vec_mean(v, n);
    float sum_sq = 0.0;
    for (int i = 0; i < n; i = i + 1) {
        float diff = v[i] - m;
        sum_sq = sum_sq + diff * diff;
    }
    float fn_val = cast<float>(n);
    return sum_sq / fn_val;
}

fn vec_std(float* v, int n) -> float {
    return sqrt(vec_variance(v, n));
}

// -------------------------------------------------------------
// 3. Matrix & Tensor Operations
// -------------------------------------------------------------

struct Matrix {
    float* data;
    int rows;
    int cols;
};

fn mat_init(Matrix* m, int r, int c) -> void {
    m.rows = r;
    m.cols = c;
    m.data = alloc<float>(r * c);
    float* d = m.data;
    for (int i = 0; i < r * c; i = i + 1) {
        d[i] = 0.0;
    }
}

fn mat_create(int r, int c) -> Matrix* {
    Matrix* m = new Matrix;
    mat_init(m, r, c);
    return m;
}

fn mat_free(Matrix* m) -> void {
    if (m.data != null) {
        free(m.data);
        m.data = null;
    }
    m.rows = 0;
    m.cols = 0;
}

fn mat_destroy(Matrix* m) -> void {
    if (m != null) {
        mat_free(m);
        free(m);
    }
}

fn mat_get(Matrix* m, int r, int c) -> float {
    float* d = m.data;
    int idx = r * m.cols + c;
    return d[idx];
}

fn mat_set(Matrix* m, int r, int c, float val) -> void {
    float* d = m.data;
    int idx = r * m.cols + c;
    d[idx] = val;
}

fn mat_fill(Matrix* m, float val) -> void {
    float* d = m.data;
    int total = m.rows * m.cols;
    for (int i = 0; i < total; i = i + 1) {
        d[i] = val;
    }
}

fn mat_zeros(Matrix* m) -> void {
    mat_fill(m, 0.0);
}

fn mat_ones(Matrix* m) -> void {
    mat_fill(m, 1.0);
}

fn mat_random(Matrix* m, float low, float high) -> void {
    float* d = m.data;
    int total = m.rows * m.cols;
    for (int i = 0; i < total; i = i + 1) {
        d[i] = ml_rand_uniform(low, high);
    }
}

fn mat_identity(Matrix* m) -> void {
    mat_zeros(m);
    int n = m.rows;
    if (m.cols < n) {
        n = m.cols;
    }
    for (int i = 0; i < n; i = i + 1) {
        mat_set(m, i, i, 1.0);
    }
}

fn mat_copy(Matrix* src, Matrix* dst) -> void {
    float* s = src.data;
    float* d = dst.data;
    int total = src.rows * src.cols;
    for (int i = 0; i < total; i = i + 1) {
        d[i] = s[i];
    }
}

fn mat_add(Matrix* a, Matrix* b, Matrix* out) -> void {
    float* da = a.data;
    float* db = b.data;
    float* dout = out.data;
    int total = a.rows * a.cols;
    for (int i = 0; i < total; i = i + 1) {
        dout[i] = da[i] + db[i];
    }
}

fn mat_sub(Matrix* a, Matrix* b, Matrix* out) -> void {
    float* da = a.data;
    float* db = b.data;
    float* dout = out.data;
    int total = a.rows * a.cols;
    for (int i = 0; i < total; i = i + 1) {
        dout[i] = da[i] - db[i];
    }
}

fn mat_scale(Matrix* a, float scalar, Matrix* out) -> void {
    float* da = a.data;
    float* dout = out.data;
    int total = a.rows * a.cols;
    for (int i = 0; i < total; i = i + 1) {
        dout[i] = da[i] * scalar;
    }
}

fn mat_hadamard(Matrix* a, Matrix* b, Matrix* out) -> void {
    float* da = a.data;
    float* db = b.data;
    float* dout = out.data;
    int total = a.rows * a.cols;
    for (int i = 0; i < total; i = i + 1) {
        dout[i] = da[i] * db[i];
    }
}

// Matrix multiplication: out = a * b (a: M x K, b: K x N => out: M x N)
fn mat_mul(Matrix* a, Matrix* b, Matrix* out) -> void {
    int m = a.rows;
    int k = a.cols;
    int n = b.cols;
    float* da = a.data;
    float* db = b.data;
    float* dout = out.data;

    for (int i = 0; i < m; i = i + 1) {
        for (int j = 0; j < n; j = j + 1) {
            float sum = 0.0;
            for (int p = 0; p < k; p = p + 1) {
                sum = sum + da[i * k + p] * db[p * n + j];
            }
            dout[i * n + j] = sum;
        }
    }
}

// Transpose: out is N x M where a is M x N
fn mat_transpose(Matrix* a, Matrix* out) -> void {
    int r = a.rows;
    int c = a.cols;
    float* da = a.data;
    float* dout = out.data;

    for (int i = 0; i < r; i = i + 1) {
        for (int j = 0; j < c; j = j + 1) {
            dout[j * r + i] = da[i * c + j];
        }
    }
}

fn mat_print(Matrix* m) -> void {
    print("Matrix [");
    print(m.rows);
    print(" x ");
    print(m.cols);
    print("]:\n");
    for (int i = 0; i < m.rows; i = i + 1) {
        print("  [");
        for (int j = 0; j < m.cols; j = j + 1) {
            print(mat_get(m, i, j));
            if (j + 1 < m.cols) {
                print(", ");
            }
        }
        print("]\n");
    }
}

// -------------------------------------------------------------
// 4. Feature Scalers & Preprocessing
// -------------------------------------------------------------

struct StandardScaler {
    float* mean;
    float* std;
    int n_features;
};

fn standard_scaler_init(StandardScaler* s, int n_features) -> void {
    s.n_features = n_features;
    s.mean = alloc<float>(n_features);
    s.std = alloc<float>(n_features);
    float* sm = s.mean;
    float* sd = s.std;
    for (int j = 0; j < n_features; j = j + 1) {
        sm[j] = 0.0;
        sd[j] = 1.0;
    }
}

fn standard_scaler_fit(StandardScaler* s, Matrix* X) -> void {
    int n = X.rows;
    int p = X.cols;
    float* sm = s.mean;
    float* sd = s.std;
    float* col_data = alloc<float>(n);

    for (int j = 0; j < p; j = j + 1) {
        for (int i = 0; i < n; i = i + 1) {
            col_data[i] = mat_get(X, i, j);
        }
        sm[j] = vec_mean(col_data, n);
        float st = vec_std(col_data, n);
        if (st < 0.00001) {
            st = 1.0;
        }
        sd[j] = st;
    }
    free(col_data);
}

fn standard_scaler_transform(StandardScaler* s, Matrix* X, Matrix* out) -> void {
    int n = X.rows;
    int p = X.cols;
    float* sm = s.mean;
    float* sd = s.std;

    for (int i = 0; i < n; i = i + 1) {
        for (int j = 0; j < p; j = j + 1) {
            float val = mat_get(X, i, j);
            float norm = (val - sm[j]) / sd[j];
            mat_set(out, i, j, norm);
        }
    }
}

fn standard_scaler_free(StandardScaler* s) -> void {
    if (s.mean != null) { free(s.mean); s.mean = null; }
    if (s.std != null) { free(s.std); s.std = null; }
    s.n_features = 0;
}

struct MinMaxScaler {
    float* min_val;
    float* max_val;
    int n_features;
};

fn minmax_scaler_init(MinMaxScaler* s, int n_features) -> void {
    s.n_features = n_features;
    s.min_val = alloc<float>(n_features);
    s.max_val = alloc<float>(n_features);
}

fn minmax_scaler_fit(MinMaxScaler* s, Matrix* X) -> void {
    int n = X.rows;
    int p = X.cols;
    float* smin = s.min_val;
    float* smax = s.max_val;

    for (int j = 0; j < p; j = j + 1) {
        float lo = mat_get(X, 0, j);
        float hi = lo;
        for (int i = 1; i < n; i = i + 1) {
            float v = mat_get(X, i, j);
            if (v < lo) { lo = v; }
            if (v > hi) { hi = v; }
        }
        smin[j] = lo;
        smax[j] = hi;
    }
}

fn minmax_scaler_transform(MinMaxScaler* s, Matrix* X, Matrix* out) -> void {
    int n = X.rows;
    int p = X.cols;
    float* smin = s.min_val;
    float* smax = s.max_val;

    for (int i = 0; i < n; i = i + 1) {
        for (int j = 0; j < p; j = j + 1) {
            float v = mat_get(X, i, j);
            float span = smax[j] - smin[j];
            if (span < 0.00001) { span = 1.0; }
            float norm = (v - smin[j]) / span;
            mat_set(out, i, j, norm);
        }
    }
}

fn minmax_scaler_free(MinMaxScaler* s) -> void {
    if (s.min_val != null) { free(s.min_val); s.min_val = null; }
    if (s.max_val != null) { free(s.max_val); s.max_val = null; }
    s.n_features = 0;
}

// -------------------------------------------------------------
// 5. Linear Regression (Supervised Learning)
// -------------------------------------------------------------

struct LinearRegression {
    float* weights;
    float bias;
    int n_features;
    float lr;
    int epochs;
};

fn linreg_init(LinearRegression* model, int n_features, float lr, int epochs) -> void {
    model.n_features = n_features;
    model.lr = lr;
    model.epochs = epochs;
    model.bias = 0.0;
    model.weights = alloc<float>(n_features);
    float* w = model.weights;
    for (int j = 0; j < n_features; j = j + 1) {
        w[j] = 0.0;
    }
}

fn linreg_predict_row(LinearRegression* model, Matrix* X, int row) -> float {
    float* w = model.weights;
    float pred = model.bias;
    for (int j = 0; j < model.n_features; j = j + 1) {
        pred = pred + w[j] * mat_get(X, row, j);
    }
    return pred;
}

fn linreg_fit(LinearRegression* model, Matrix* X, float* y) -> void {
    int n = X.rows;
    int p = model.n_features;
    float* w = model.weights;
    float* dW = alloc<float>(p);

    for (int ep = 0; ep < model.epochs; ep = ep + 1) {
        // Reset gradients
        for (int j = 0; j < p; j = j + 1) {
            dW[j] = 0.0;
        }
        float dB = 0.0;

        // Compute gradients across all samples
        for (int i = 0; i < n; i = i + 1) {
            float pred = linreg_predict_row(model, X, i);
            float error = pred - y[i];

            for (int j = 0; j < p; j = j + 1) {
                dW[j] = dW[j] + error * mat_get(X, i, j);
            }
            dB = dB + error;
        }

        // Apply gradient descent update: W = W - lr * (1/n) * dW
        float fn_val = cast<float>(n);
        float factor = model.lr / fn_val;
        for (int j = 0; j < p; j = j + 1) {
            w[j] = w[j] - factor * dW[j];
        }
        model.bias = model.bias - factor * dB;
    }

    free(dW);
}

fn linreg_predict(LinearRegression* model, Matrix* X, float* out_y) -> void {
    for (int i = 0; i < X.rows; i = i + 1) {
        out_y[i] = linreg_predict_row(model, X, i);
    }
}

fn linreg_free(LinearRegression* model) -> void {
    if (model.weights != null) {
        free(model.weights);
        model.weights = null;
    }
    model.n_features = 0;
}

// -------------------------------------------------------------
// 6. Logistic Regression (Binary Classification)
// -------------------------------------------------------------

struct LogisticRegression {
    float* weights;
    float bias;
    int n_features;
    float lr;
    int epochs;
};

fn logreg_init(LogisticRegression* model, int n_features, float lr, int epochs) -> void {
    model.n_features = n_features;
    model.lr = lr;
    model.epochs = epochs;
    model.bias = 0.0;
    model.weights = alloc<float>(n_features);
    float* w = model.weights;
    for (int j = 0; j < n_features; j = j + 1) {
        w[j] = 0.0;
    }
}

fn logreg_predict_proba_row(LogisticRegression* model, Matrix* X, int row) -> float {
    float* w = model.weights;
    float z = model.bias;
    for (int j = 0; j < model.n_features; j = j + 1) {
        z = z + w[j] * mat_get(X, row, j);
    }
    return ml_sigmoid(z);
}

fn logreg_fit(LogisticRegression* model, Matrix* X, float* y) -> void {
    int n = X.rows;
    int p = model.n_features;
    float* w = model.weights;
    float* dW = alloc<float>(p);

    for (int ep = 0; ep < model.epochs; ep = ep + 1) {
        for (int j = 0; j < p; j = j + 1) {
            dW[j] = 0.0;
        }
        float dB = 0.0;

        for (int i = 0; i < n; i = i + 1) {
            float prob = logreg_predict_proba_row(model, X, i);
            float error = prob - y[i];

            for (int j = 0; j < p; j = j + 1) {
                dW[j] = dW[j] + error * mat_get(X, i, j);
            }
            dB = dB + error;
        }

        float fn_val = cast<float>(n);
        float factor = model.lr / fn_val;
        for (int j = 0; j < p; j = j + 1) {
            w[j] = w[j] - factor * dW[j];
        }
        model.bias = model.bias - factor * dB;
    }

    free(dW);
}

fn logreg_predict_proba(LogisticRegression* model, Matrix* X, float* out_prob) -> void {
    for (int i = 0; i < X.rows; i = i + 1) {
        out_prob[i] = logreg_predict_proba_row(model, X, i);
    }
}

fn logreg_predict(LogisticRegression* model, Matrix* X, float* out_y, float threshold) -> void {
    for (int i = 0; i < X.rows; i = i + 1) {
        float prob = logreg_predict_proba_row(model, X, i);
        if (prob >= threshold) {
            out_y[i] = 1.0;
        } else {
            out_y[i] = 0.0;
        }
    }
}

fn logreg_free(LogisticRegression* model) -> void {
    if (model.weights != null) {
        free(model.weights);
        model.weights = null;
    }
    model.n_features = 0;
}

// -------------------------------------------------------------
// 7. K-Nearest Neighbors (KNN Classification)
// -------------------------------------------------------------

struct KNNClassifier {
    Matrix* X_train;
    float* y_train;
    int n_samples;
    int n_features;
    int k;
};

fn knn_init(KNNClassifier* model, int k) -> void {
    model.k = k;
    model.X_train = null;
    model.y_train = null;
    model.n_samples = 0;
    model.n_features = 0;
}

fn knn_fit(KNNClassifier* model, Matrix* X, float* y) -> void {
    model.X_train = X;
    model.y_train = y;
    model.n_samples = X.rows;
    model.n_features = X.cols;
}

fn knn_predict_one(KNNClassifier* model, float* x_sample) -> float {
    int n = model.n_samples;
    int p = model.n_features;
    int k = model.k;
    if (k > n) { k = n; }

    float* dists = alloc<float>(n);
    int* indices = alloc<int>(n);

    // Compute distance to each training sample
    float* row_buf = alloc<float>(p);
    for (int i = 0; i < n; i = i + 1) {
        for (int j = 0; j < p; j = j + 1) {
            row_buf[j] = mat_get(model.X_train, i, j);
        }
        dists[i] = vec_dist(x_sample, row_buf, p);
        indices[i] = i;
    }
    free(row_buf);

    // Find k smallest distances using partial selection sort
    for (int i = 0; i < k; i = i + 1) {
        int min_idx = i;
        for (int j = i + 1; j < n; j = j + 1) {
            if (dists[j] < dists[min_idx]) {
                min_idx = j;
            }
        }
        // Swap distance
        float td = dists[i];
        dists[i] = dists[min_idx];
        dists[min_idx] = td;
        // Swap index
        int ti = indices[i];
        indices[i] = indices[min_idx];
        indices[min_idx] = ti;
    }

    // Majority voting for binary / continuous target
    float sum_labels = 0.0;
    float* yt = model.y_train;
    for (int i = 0; i < k; i = i + 1) {
        int train_idx = indices[i];
        sum_labels = sum_labels + yt[train_idx];
    }

    free(dists);
    free(indices);

    float fk = cast<float>(k);
    float avg = sum_labels / fk;
    if (avg >= 0.5) {
        return 1.0;
    }
    return 0.0;
}

fn knn_predict(KNNClassifier* model, Matrix* X_test, float* out_y) -> void {
    int n = X_test.rows;
    int p = model.n_features;
    float* sample = alloc<float>(p);

    for (int i = 0; i < n; i = i + 1) {
        for (int j = 0; j < p; j = j + 1) {
            sample[j] = mat_get(X_test, i, j);
        }
        out_y[i] = knn_predict_one(model, sample);
    }
    free(sample);
}

// -------------------------------------------------------------
// 8. K-Means Clustering (Unsupervised Learning)
// -------------------------------------------------------------

struct KMeans {
    int k;
    int max_iters;
    int n_features;
    Matrix* centroids;
    int* labels;
    float inertia;
};

fn kmeans_init(KMeans* km, int k, int max_iters) -> void {
    km.k = k;
    km.max_iters = max_iters;
    km.centroids = null;
    km.labels = null;
    km.inertia = 0.0;
}

fn kmeans_fit(KMeans* km, Matrix* X) -> void {
    int n = X.rows;
    int p = X.cols;
    int k = km.k;
    km.n_features = p;

    if (km.centroids == null) {
        km.centroids = mat_create(k, p);
    }
    if (km.labels == null) {
        km.labels = alloc<int>(n);
    }

    // Initialize centroids by choosing first k distinct samples or random
    for (int c = 0; c < k; c = c + 1) {
        int pick_idx = (c * (n / k)) % n;
        for (int j = 0; j < p; j = j + 1) {
            mat_set(km.centroids, c, j, mat_get(X, pick_idx, j));
        }
    }

    int* kl = km.labels;
    float* sample_buf = alloc<float>(p);
    float* centroid_buf = alloc<float>(p);
    int* cluster_sizes = alloc<int>(k);
    Matrix* new_centroids = mat_create(k, p);

    for (int iter = 0; iter < km.max_iters; iter = iter + 1) {
        // 1. Assignment Step: assign each sample to closest centroid
        for (int i = 0; i < n; i = i + 1) {
            for (int j = 0; j < p; j = j + 1) {
                sample_buf[j] = mat_get(X, i, j);
            }

            int best_c = 0;
            float min_d = 99999999.0;
            for (int c = 0; c < k; c = c + 1) {
                for (int j = 0; j < p; j = j + 1) {
                    centroid_buf[j] = mat_get(km.centroids, c, j);
                }
                float d = vec_dist_sq(sample_buf, centroid_buf, p);
                if (d < min_d) {
                    min_d = d;
                    best_c = c;
                }
            }
            kl[i] = best_c;
        }

        // 2. Update Step: compute new centroids as mean of assigned samples
        mat_zeros(new_centroids);
        for (int c = 0; c < k; c = c + 1) {
            cluster_sizes[c] = 0;
        }

        for (int i = 0; i < n; i = i + 1) {
            int c = kl[i];
            cluster_sizes[c] = cluster_sizes[c] + 1;
            for (int j = 0; j < p; j = j + 1) {
                float cur = mat_get(new_centroids, c, j);
                mat_set(new_centroids, c, j, cur + mat_get(X, i, j));
            }
        }

        for (int c = 0; c < k; c = c + 1) {
            int size = cluster_sizes[c];
            if (size > 0) {
                float fsize = cast<float>(size);
                for (int j = 0; j < p; j = j + 1) {
                    float sum_val = mat_get(new_centroids, c, j);
                    mat_set(km.centroids, c, j, sum_val / fsize);
                }
            }
        }
    }

    // Compute final inertia (sum of squared distances to centroid)
    float total_inertia = 0.0;
    for (int i = 0; i < n; i = i + 1) {
        int c = kl[i];
        for (int j = 0; j < p; j = j + 1) {
            sample_buf[j] = mat_get(X, i, j);
            centroid_buf[j] = mat_get(km.centroids, c, j);
        }
        total_inertia = total_inertia + vec_dist_sq(sample_buf, centroid_buf, p);
    }
    km.inertia = total_inertia;

    free(sample_buf);
    free(centroid_buf);
    free(cluster_sizes);
    mat_destroy(new_centroids);
}

fn kmeans_predict_one(KMeans* km, float* x_sample) -> int {
    int p = km.n_features;
    int k = km.k;
    float* centroid_buf = alloc<float>(p);

    int best_c = 0;
    float min_d = 99999999.0;
    for (int c = 0; c < k; c = c + 1) {
        for (int j = 0; j < p; j = j + 1) {
            centroid_buf[j] = mat_get(km.centroids, c, j);
        }
        float d = vec_dist_sq(x_sample, centroid_buf, p);
        if (d < min_d) {
            min_d = d;
            best_c = c;
        }
    }
    free(centroid_buf);
    return best_c;
}

fn kmeans_free(KMeans* km) -> void {
    if (km.centroids != null) {
        mat_destroy(km.centroids);
        km.centroids = null;
    }
    if (km.labels != null) {
        free(km.labels);
        km.labels = null;
    }
}

// -------------------------------------------------------------
// 9. Evaluation Metrics
// -------------------------------------------------------------

fn ml_mse(float* y_true, float* y_pred, int n) -> float {
    if (n <= 0) { return 0.0; }
    float sum = 0.0;
    for (int i = 0; i < n; i = i + 1) {
        float diff = y_true[i] - y_pred[i];
        sum = sum + diff * diff;
    }
    float fn_val = cast<float>(n);
    return sum / fn_val;
}

fn ml_rmse(float* y_true, float* y_pred, int n) -> float {
    return sqrt(ml_mse(y_true, y_pred, n));
}

fn ml_mae(float* y_true, float* y_pred, int n) -> float {
    if (n <= 0) { return 0.0; }
    float sum = 0.0;
    for (int i = 0; i < n; i = i + 1) {
        sum = sum + ml_abs(y_true[i] - y_pred[i]);
    }
    float fn_val = cast<float>(n);
    return sum / fn_val;
}

fn ml_r2(float* y_true, float* y_pred, int n) -> float {
    if (n <= 1) { return 0.0; }
    float m = vec_mean(y_true, n);
    float ss_tot = 0.0;
    float ss_res = 0.0;
    for (int i = 0; i < n; i = i + 1) {
        float yt = y_true[i];
        float yp = y_pred[i];
        float d_tot = yt - m;
        float d_res = yt - yp;
        ss_tot = ss_tot + d_tot * d_tot;
        ss_res = ss_res + d_res * d_res;
    }
    if (ss_tot < 0.00001) { return 0.0; }
    return 1.0 - (ss_res / ss_tot);
}

fn ml_accuracy(float* y_true, float* y_pred, int n) -> float {
    if (n <= 0) { return 0.0; }
    int correct = 0;
    for (int i = 0; i < n; i = i + 1) {
        float diff = y_true[i] - y_pred[i];
        if (ml_abs(diff) < 0.5) {
            correct = correct + 1;
        }
    }
    float fc = cast<float>(correct);
    float fn_val = cast<float>(n);
    return fc / fn_val;
}

fn ml_confusion_matrix(float* y_true, float* y_pred, int n, int* tp, int* fp, int* tn, int* fn_out) -> void {
    *tp = 0;
    *fp = 0;
    *tn = 0;
    *fn_out = 0;

    for (int i = 0; i < n; i = i + 1) {
        int actual = 0;
        int predicted = 0;
        if (y_true[i] >= 0.5) { actual = 1; }
        if (y_pred[i] >= 0.5) { predicted = 1; }

        if (actual == 1 && predicted == 1) { *tp = *tp + 1; }
        if (actual == 0 && predicted == 1) { *fp = *fp + 1; }
        if (actual == 0 && predicted == 0) { *tn = *tn + 1; }
        if (actual == 1 && predicted == 0) { *fn_out = *fn_out + 1; }
    }
}
