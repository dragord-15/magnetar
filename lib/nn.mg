// ============================================================================
// Magnetar Standard Library: Neural Networks & Deep Learning (lib/nn.mg)
//
// Multi-Layer Perceptron (MLP) Artificial Neural Network Engine:
//   - Fully Connected (Dense) Layers
//   - Activation Functions: Sigmoid, ReLU, Tanh, LeakyReLU, Linear
//   - Forward Propagation
//   - Backpropagation with Chain Rule Gradients
//   - Gradient Descent Optimizer with customizable Learning Rate
//   - Training on multi-dimensional inputs and multi-target outputs (XOR, etc.)
// ============================================================================

use "lib/ml.mg";

// Activation function identifiers
const int NN_ACT_LINEAR     = 0;
const int NN_ACT_SIGMOID    = 1;
const int NN_ACT_RELU       = 2;
const int NN_ACT_TANH       = 3;
const int NN_ACT_LEAKY_RELU = 4;

// -------------------------------------------------------------
// 1. Activation Functions & Their Derivatives
// -------------------------------------------------------------

fn nn_activate(float z, int act) -> float {
    if (act == NN_ACT_SIGMOID) {
        return ml_sigmoid(z);
    }
    if (act == NN_ACT_RELU) {
        if (z > 0.0) { return z; }
        return 0.0;
    }
    if (act == NN_ACT_TANH) {
        if (z > 20.0) { return 1.0; }
        if (z < -20.0) { return -1.0; }
        float ez = exp(z);
        float emz = exp(0.0 - z);
        return (ez - emz) / (ez + emz);
    }
    if (act == NN_ACT_LEAKY_RELU) {
        if (z > 0.0) { return z; }
        return 0.01 * z;
    }
    return z; // NN_ACT_LINEAR
}

// Derivative computed with respect to output activation 'a = f(z)'
fn nn_derivative(float a, int act) -> float {
    if (act == NN_ACT_SIGMOID) {
        return a * (1.0 - a);
    }
    if (act == NN_ACT_RELU) {
        if (a > 0.0) { return 1.0; }
        return 0.0;
    }
    if (act == NN_ACT_TANH) {
        return 1.0 - a * a;
    }
    if (act == NN_ACT_LEAKY_RELU) {
        if (a > 0.0) { return 1.0; }
        return 0.01;
    }
    return 1.0; // NN_ACT_LINEAR
}

// -------------------------------------------------------------
// 2. Dense Layer Definition
// -------------------------------------------------------------

struct DenseLayer {
    int in_features;
    int out_features;
    int activation;

    Matrix* weights; // Matrix [out_features x in_features]
    float* biases;   // Array [out_features]
    float* inputs;   // Cache of input activations [in_features]
    float* outputs;  // Cache of output activations [out_features]
    float* deltas;   // Error deltas [out_features]
};

fn layer_init(DenseLayer* l, int in_feat, int out_feat, int act) -> void {
    l.in_features = in_feat;
    l.out_features = out_feat;
    l.activation = act;

    l.weights = mat_create(out_feat, in_feat);
    float fin = cast<float>(in_feat);
    float limit = 1.0 / sqrt(fin);
    mat_random(l.weights, 0.0 - limit, limit);

    l.biases = alloc<float>(out_feat);
    l.inputs = alloc<float>(in_feat);
    l.outputs = alloc<float>(out_feat);
    l.deltas = alloc<float>(out_feat);

    float* b = l.biases;
    float* in_p = l.inputs;
    float* out_p = l.outputs;
    float* delt = l.deltas;

    for (int i = 0; i < out_feat; i = i + 1) {
        b[i] = 0.0;
        out_p[i] = 0.0;
        delt[i] = 0.0;
    }
    for (int j = 0; j < in_feat; j = j + 1) {
        in_p[j] = 0.0;
    }
}

fn layer_forward(DenseLayer* l, float* in_vec) -> void {
    float* in_p = l.inputs;
    for (int j = 0; j < l.in_features; j = j + 1) {
        in_p[j] = in_vec[j];
    }

    float* b = l.biases;
    float* out_p = l.outputs;
    for (int i = 0; i < l.out_features; i = i + 1) {
        float sum = b[i];
        for (int j = 0; j < l.in_features; j = j + 1) {
            float w = mat_get(l.weights, i, j);
            sum = sum + w * in_vec[j];
        }
        out_p[i] = nn_activate(sum, l.activation);
    }
}

fn layer_free(DenseLayer* l) -> void {
    if (l.weights != null) {
        mat_destroy(l.weights);
        l.weights = null;
    }
    if (l.biases != null)  { free(l.biases);  l.biases = null; }
    if (l.inputs != null)  { free(l.inputs);  l.inputs = null; }
    if (l.outputs != null) { free(l.outputs); l.outputs = null; }
    if (l.deltas != null)  { free(l.deltas);  l.deltas = null; }
}

// -------------------------------------------------------------
// 3. Neural Network (MLP)
// -------------------------------------------------------------

struct NeuralNetwork {
    DenseLayer* l0;
    DenseLayer* l1;
    DenseLayer* l2;
    DenseLayer* l3;
    DenseLayer* l4;
    int num_layers;
    float learning_rate;
};

fn nn_get_layer(NeuralNetwork* net, int idx) -> DenseLayer* {
    if (idx == 0) { return net.l0; }
    if (idx == 1) { return net.l1; }
    if (idx == 2) { return net.l2; }
    if (idx == 3) { return net.l3; }
    if (idx == 4) { return net.l4; }
    return null;
}

fn nn_set_layer(NeuralNetwork* net, int idx, DenseLayer* l) -> void {
    if (idx == 0) { net.l0 = l; }
    if (idx == 1) { net.l1 = l; }
    if (idx == 2) { net.l2 = l; }
    if (idx == 3) { net.l3 = l; }
    if (idx == 4) { net.l4 = l; }
}

fn nn_init(NeuralNetwork* net, float lr) -> void {
    net.l0 = null;
    net.l1 = null;
    net.l2 = null;
    net.l3 = null;
    net.l4 = null;
    net.num_layers = 0;
    net.learning_rate = lr;
}

fn nn_add_layer(NeuralNetwork* net, int in_feat, int out_feat, int act) -> void {
    if (net.num_layers >= 5) {
        print("Error: Max 5 layers reached!\n");
        return;
    }
    DenseLayer* l = new DenseLayer;
    layer_init(l, in_feat, out_feat, act);
    nn_set_layer(net, net.num_layers, l);
    net.num_layers = net.num_layers + 1;
}

fn nn_forward(NeuralNetwork* net, float* in_vec, float* out_vec) -> void {
    float* cur_in = in_vec;
    for (int k = 0; k < net.num_layers; k = k + 1) {
        DenseLayer* l = nn_get_layer(net, k);
        layer_forward(l, cur_in);
        cur_in = l.outputs;
    }

    DenseLayer* last = nn_get_layer(net, net.num_layers - 1);
    float* last_out = last.outputs;
    for (int i = 0; i < last.out_features; i = i + 1) {
        out_vec[i] = last_out[i];
    }
}

// Backpropagation: computes deltas and updates weights/biases
fn nn_train_step(NeuralNetwork* net, float* in_vec, float* target_vec) -> float {
    // 1. Forward pass
    DenseLayer* last = nn_get_layer(net, net.num_layers - 1);
    float* pred = alloc<float>(last.out_features);
    nn_forward(net, in_vec, pred);

    // 2. Output layer delta: delta_i = (a_i - y_i) * f'(a_i)
    float* last_delt = last.deltas;
    float* last_out = last.outputs;
    float total_loss = 0.0;

    for (int i = 0; i < last.out_features; i = i + 1) {
        float err = last_out[i] - target_vec[i];
        total_loss = total_loss + err * err;
        float deriv = nn_derivative(last_out[i], last.activation);
        last_delt[i] = err * deriv;
    }
    total_loss = total_loss * 0.5;

    // 3. Hidden layers backward pass: delta_j = (sum_k W_kj * delta_k) * f'(a_j)
    for (int k = net.num_layers - 2; k >= 0; k = k - 1) {
        DenseLayer* cur = nn_get_layer(net, k);
        DenseLayer* next = nn_get_layer(net, k + 1);

        float* cur_delt = cur.deltas;
        float* cur_out = cur.outputs;
        float* next_delt = next.deltas;

        for (int j = 0; j < cur.out_features; j = j + 1) {
            float sum_err = 0.0;
            for (int p = 0; p < next.out_features; p = p + 1) {
                float w_next = mat_get(next.weights, p, j);
                sum_err = sum_err + w_next * next_delt[p];
            }
            float deriv = nn_derivative(cur_out[j], cur.activation);
            cur_delt[j] = sum_err * deriv;
        }
    }

    // 4. Weight and bias updates: W = W - lr * (delta * a_prev), b = b - lr * delta
    float lr = net.learning_rate;
    for (int k = 0; k < net.num_layers; k = k + 1) {
        DenseLayer* l = nn_get_layer(net, k);
        float* l_delt = l.deltas;
        float* l_in = l.inputs;
        float* l_b = l.biases;

        for (int i = 0; i < l.out_features; i = i + 1) {
            float d = l_delt[i];
            for (int j = 0; j < l.in_features; j = j + 1) {
                float cur_w = mat_get(l.weights, i, j);
                mat_set(l.weights, i, j, cur_w - lr * d * l_in[j]);
            }
            l_b[i] = l_b[i] - lr * d;
        }
    }

    free(pred);
    return total_loss;
}

fn nn_train(NeuralNetwork* net, Matrix* X, Matrix* Y, int epochs, int print_every) -> void {
    int n_samples = X.rows;
    int in_dim = X.cols;
    int out_dim = Y.cols;

    float* x_buf = alloc<float>(in_dim);
    float* y_buf = alloc<float>(out_dim);

    for (int ep = 1; ep <= epochs; ep = ep + 1) {
        float epoch_loss = 0.0;
        for (int i = 0; i < n_samples; i = i + 1) {
            for (int j = 0; j < in_dim; j = j + 1) {
                x_buf[j] = mat_get(X, i, j);
            }
            for (int j = 0; j < out_dim; j = j + 1) {
                y_buf[j] = mat_get(Y, i, j);
            }
            float loss = nn_train_step(net, x_buf, y_buf);
            epoch_loss = epoch_loss + loss;
        }

        if (print_every > 0 && (ep % print_every == 0 || ep == 1 || ep == epochs)) {
            float fn_samples = cast<float>(n_samples);
            float avg_loss = epoch_loss / fn_samples;
            print("Epoch [");
            print(ep);
            print("/");
            print(epochs);
            print("] - Loss: ");
            print(avg_loss);
            print("\n");
        }
    }

    free(x_buf);
    free(y_buf);
}

fn nn_predict(NeuralNetwork* net, Matrix* X, Matrix* out_pred) -> void {
    int n_samples = X.rows;
    int in_dim = X.cols;
    int out_dim = out_pred.cols;

    float* x_buf = alloc<float>(in_dim);
    float* y_buf = alloc<float>(out_dim);

    for (int i = 0; i < n_samples; i = i + 1) {
        for (int j = 0; j < in_dim; j = j + 1) {
            x_buf[j] = mat_get(X, i, j);
        }
        nn_forward(net, x_buf, y_buf);
        for (int j = 0; j < out_dim; j = j + 1) {
            mat_set(out_pred, i, j, y_buf[j]);
        }
    }

    free(x_buf);
    free(y_buf);
}

fn nn_free(NeuralNetwork* net) -> void {
    for (int k = 0; k < net.num_layers; k = k + 1) {
        DenseLayer* l = nn_get_layer(net, k);
        if (l != null) {
            layer_free(l);
            free(l);
            nn_set_layer(net, k, null);
        }
    }
    net.num_layers = 0;
}
